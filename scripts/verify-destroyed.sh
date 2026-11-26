#!/usr/bin/env bash
# Phase 3: prove nothing billable is left. Exits non-zero if anything remains.
# Writes proof/phase3-destroy/verify-destroyed.txt (account ids redacted).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. scripts/lib-aws.sh
OUT=proof/phase3-destroy/verify-destroyed.txt
mkdir -p proof/phase3-destroy
FAIL=0
{
echo "verify-destroyed: project=$PROJECT region=$AWS_REGION profile=$AWS_PROFILE at $(date -u +%FT%TZ)"
require_identity || { echo "AWS credentials unusable"; exit 2; }

check() { # description, command output that must be empty
  local what=$1 found=$2
  if [ -z "$found" ] || [ "$found" = "None" ]; then echo "OK    none: $what"; else echo "FAIL  $what still exists: $found"; FAIL=1; fi
}

check "ECS clusters"        "$(aws ecs list-clusters --query "clusterArns[?contains(@, '$PROJECT')]" --output text)"
check "ALBs"                "$(aws elbv2 describe-load-balancers --query "LoadBalancers[?contains(LoadBalancerName, '$PROJECT')].LoadBalancerName" --output text 2>/dev/null)"
check "target groups"       "$(aws elbv2 describe-target-groups --query "TargetGroups[?contains(TargetGroupName, '$PROJECT')].TargetGroupName" --output text 2>/dev/null)"
check "RDS instances"       "$(aws rds describe-db-instances --query "DBInstances[?contains(DBInstanceIdentifier, '$PROJECT')].DBInstanceIdentifier" --output text)"
check "ElastiCache clusters" "$(aws elasticache describe-cache-clusters --query "CacheClusters[?contains(CacheClusterId, '$PROJECT')].CacheClusterId" --output text)"
check "CloudFront distributions" "$(aws cloudfront list-distributions --query "DistributionList.Items[?contains(Comment, '$PROJECT')].Id" --output text 2>/dev/null)"
check "S3 buckets"          "$(aws s3api list-buckets --query "Buckets[?starts_with(Name, '$PROJECT')].Name" --output text)"
check "ECR repositories"    "$(aws ecr describe-repositories --query "repositories[?starts_with(repositoryName, '$PROJECT/')].repositoryName" --output text 2>/dev/null)"
check "NAT gateways (any not deleted)" "$(aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=$PROJECT --query "NatGateways[?State!='deleted'].NatGatewayId" --output text)"
check "VPCs tagged Project" "$(aws ec2 describe-vpcs --filters Name=tag:Project,Values=$PROJECT --query 'Vpcs[].VpcId' --output text)"
check "Cloud Map namespaces" "$(aws servicediscovery list-namespaces --query "Namespaces[?Name=='vsa.local'].Id" --output text)"
check "CloudWatch log groups" "$(aws logs describe-log-groups --log-group-name-prefix "/$PROJECT" --query 'logGroups[].logGroupName' --output text)"
check "IAM roles"           "$(aws iam list-roles --query "Roles[?starts_with(RoleName, '$PROJECT-')].RoleName" --output text)"

echo "-- resource groups tagging API (Project=$PROJECT); may lag for a few minutes after deletion, so each hit is confirmed directly --"
for attempt in 1 2 3 4 5 6; do
  ARNS=$(aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=$PROJECT --query 'ResourceTagMappingList[].ResourceARN' --output text)
  [ -z "$ARNS" ] && break
  REAL=""
  for arn in $ARNS; do
    id=${arn##*[/:]}
    case "$arn" in
      *:ecs:*:cluster/*)         aws ecs describe-clusters --clusters "$arn" --query "clusters[?status!='INACTIVE'].clusterArn" --output text | grep -q . && REAL="$REAL $arn" ;;
      *:ecs:*:service/*)         cl=$(echo "$arn" | awk -F/ '{print $2}')
                                 aws ecs describe-services --cluster "$cl" --services "$arn" --query "services[?status!='INACTIVE'].serviceArn" --output text 2>/dev/null | grep -q . && REAL="$REAL $arn" ;;
      *:ecs:*:task-definition/*) aws ecs describe-task-definition --task-definition "$arn" --query taskDefinition.status --output text 2>/dev/null | grep -qx ACTIVE && REAL="$REAL $arn" ;; # INACTIVE definitions are not billable
      *:rds:*:db:*)             aws rds describe-db-instances --db-instance-identifier "$id" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *:elasticache:*:cluster:*) aws elasticache describe-cache-clusters --cache-cluster-id "$id" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *:cloudfront::*)           aws cloudfront get-distribution --id "$id" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *:elasticloadbalancing:*)  aws elbv2 describe-load-balancers --load-balancer-arns "$arn" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *:ec2:*:vpc/*)             aws ec2 describe-vpcs --vpc-ids "$id" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *:s3:::*)                  aws s3api head-bucket --bucket "$id" >/dev/null 2>&1 && REAL="$REAL $arn" ;;
      *)                         REAL="$REAL $arn" ;; # unknown type: treat as still present
    esac
  done
  [ -z "$REAL" ] && { echo "OK    tagging API only lists stale (already deleted) entries: $(echo $ARNS | wc -w)"; ARNS=""; break; }
  echo "tagging API attempt $attempt: still present:$REAL; waiting 30s"; sleep 30
  ARNS=$REAL
done
[ -z "${ARNS// /}" ] && echo "OK    nothing billable tagged Project=$PROJECT" || { echo "FAIL  resources remain:$ARNS"; FAIL=1; }

[ $FAIL -eq 0 ] && echo "RESULT: ALL CLEAR (nothing billable left)" || echo "RESULT: RESOURCES REMAIN"
exit $FAIL
} 2>&1 | redact | tee "$OUT"
exit "${PIPESTATUS[0]}"
