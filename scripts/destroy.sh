#!/usr/bin/env bash
# Phase 3: tear everything down. Idempotent and safe to re-run.
# First removes what would block terraform destroy (running ECS tasks, S3 objects, ECR images), then destroys.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. scripts/lib-aws.sh

if ! require_identity; then echo "AWS credentials unusable for profile $AWS_PROFILE"; exit 1; fi

CLUSTER=$(tf_out cluster); BUCKET=$(tf_out widget_bucket)
[ -n "$CLUSTER" ] || CLUSTER=$PROJECT

echo "== scale ECS services to 0 =="
for svc in $(aws ecs list-services --cluster "$CLUSTER" --query 'serviceArns[]' --output text 2>/dev/null); do
  aws ecs update-service --cluster "$CLUSTER" --service "$svc" --desired-count 0 >/dev/null 2>&1 && echo "scaled $(basename "$svc") to 0"
done

echo "== empty the widget S3 bucket =="
if [ -n "$BUCKET" ] && aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  aws s3 rm "s3://$BUCKET" --recursive >/dev/null && echo "emptied $BUCKET"
fi

echo "== delete ECR images =="
for repo in $(aws ecr describe-repositories --query "repositories[?starts_with(repositoryName, '$PROJECT/')].repositoryName" --output text 2>/dev/null); do
  ids=$(aws ecr list-images --repository-name "$repo" --query 'imageIds[]' --output json 2>/dev/null)
  if [ -n "$ids" ] && [ "$ids" != "[]" ]; then
    aws ecr batch-delete-image --repository-name "$repo" --image-ids "$ids" >/dev/null 2>&1 && echo "emptied $repo"
  fi
done

echo "== terraform destroy =="
terraform -chdir=infra init -input=false >/dev/null
for attempt in 1 2 3; do
  terraform -chdir=infra destroy -input=false -auto-approve && { echo "terraform destroy complete"; exit 0; }
  echo "destroy attempt $attempt failed; retrying in 30s (eventual consistency)"; sleep 30
done
echo "terraform destroy did not complete; re-run scripts/destroy.sh"; exit 1
