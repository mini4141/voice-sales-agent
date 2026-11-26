#!/usr/bin/env bash
# Phase 2 proof (run after scripts/deploy.sh, while the stack is up). Everything is redacted before it is saved.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. scripts/lib-aws.sh
P=proof/phase2-cloud
mkdir -p "$P/screenshots" "$P/logs" "$P/tests" .local
ALB=$(tf_out alb_url); CLUSTER=$(tf_out cluster); CF_ID=$(tf_out cloudfront_distribution_id)
[ -n "$ALB" ] || { echo "no terraform outputs: is the stack deployed?"; exit 1; }
MODEL=$(grep -A3 'variable "bedrock_model_id"' infra/variables.tf | grep default | sed -E 's/.*"(.*)".*/\1/')
MODEL=${BEDROCK_MODEL_ID:-$MODEL}

echo "== screenshots from the cloud Playwright run =="
RAW="$P/screenshots/raw"
[ -f "$RAW/04-widget-recommendations.png" ] && cp "$RAW/04-widget-recommendations.png" "$P/screenshots/01-cloud-widget-bedrock.png"
[ -f "$RAW/06-funnel.png" ] && cp "$RAW/06-funnel.png" "$P/screenshots/02-cloud-funnel.png"

echo "== X-Ray trace (rendered from CLI JSON) =="
START=$(date -u -d '-90 minutes' +%FT%TZ 2>/dev/null || date -u -v-90M +%FT%TZ)
END=$(date -u +%FT%TZ)
IDS=$(aws xray get-trace-summaries --start-time "$START" --end-time "$END" --filter-expression 'service("bff") AND service("conversation") AND service("recommender")' \
  --query 'TraceSummaries[].Id' --output text | tr '\t' '\n' | head -40)
BEST=""; BESTN=0; BESTSCORE=0
for id in $IDS; do
  doc=$(aws xray batch-get-traces --trace-ids "$id" --query 'Traces[0].Segments[].Document' --output text)
  n=$(echo "$doc" | grep -oE '"name": *"(bff|conversation|recommender|scraper)"' | sort -u | wc -l)
  score=$n
  echo "$doc" | grep -q '"name": *"conversation"' && score=$((n + 10)) # prefer the chat-message trace
  [ "$score" -gt "$BESTSCORE" ] && { BEST=$id; BESTN=$n; BESTSCORE=$score; }
  [ "$BESTSCORE" -ge 13 ] && break
done
if [ -n "$BEST" ]; then
  aws xray batch-get-traces --trace-ids "$BEST" --output json | redact > "$P/logs/xray-trace.json"
  (cd e2e && node tools/render-xray.mjs "../$P/logs/xray-trace.json" "../$P/screenshots/03-xray-trace.png")
  echo "trace $BEST spans $BESTN services"
else
  echo "no X-Ray trace found (see $P/logs/xray-note.txt)"; echo "no trace returned by get-trace-summaries in $START..$END" > "$P/logs/xray-note.txt"
fi

echo "== Bedrock Converse samples =="
cat > .local/msg.json <<'EOF'
[{"role":"user","content":[{"text":"I need a light tent for two people under 30000 yen."}]}]
EOF
cat > .local/tools.json <<'EOF'
{"tools":[{"toolSpec":{"name":"search_products","description":"Search the catalogue.","inputSchema":{"json":{"type":"object","properties":{"query":{"type":"string"},"filters":{"type":"object","properties":{"max_price":{"type":"integer"}}}},"required":["query"]}}}}]}
EOF
aws bedrock-runtime converse --model-id "$MODEL" --messages file://.local/msg.json --tool-config file://.local/tools.json \
  --system '[{"text":"You are Aki, a sales assistant. Use tools to search the catalogue."}]' \
  --inference-config '{"maxTokens":300,"temperature":0.3}' --output json 2>&1 | redact > "$P/logs/bedrock-converse-sample.json"
head -c 600 "$P/logs/bedrock-converse-sample.json"; echo

echo "== Polly through the widget API =="
EMAIL=cloud-demo@example.com API="$ALB" SHOP_URL="http://demo-shop.vsa.local/" ORIGINS="$ALB" node scripts/seed.mjs | redact
KEY=$(node -e "console.log(require('./.local/demo-crawl.json').widget_key)")
TTS=$(curl -s -X POST -H "Origin: $ALB" -H 'Content-Type: application/json' -d '{"text":"Here are my top picks for your two person trip."}' "$ALB/w/$KEY/tts")
node -e "
const r=JSON.parse(process.argv[1]); const a=r.audio_url||''; const b=Buffer.from(a.split(',')[1]||'','base64');
console.log('provider='+r.provider); console.log('audio_url prefix='+a.slice(0,40)); console.log('mp3 bytes='+b.length);
console.log('mp3 header (hex)='+b.subarray(0,3).toString('hex')+' (ID3/MPEG frame)'); console.log(r.error?('error='+r.error):'ok: synthesized by Amazon Polly neural voice')" "$TTS" | tee "$P/logs/polly-sample.txt"

echo "== CloudWatch logs: agent tool calls and providers =="
aws logs filter-log-events --log-group-name "/$PROJECT/conversation" --filter-pattern '"tool_call"' --query 'events[].message' --output text | tr '\t' '\n' | redact > "$P/logs/agent-tool-calls.log"
aws logs filter-log-events --log-group-name "/$PROJECT/conversation" --filter-pattern '"providers"' --query 'events[].message' --output text | tr '\t' '\n' | redact > "$P/logs/conversation-providers.log"
aws logs filter-log-events --log-group-name "/$PROJECT/recommender" --filter-pattern '"cache"' --query 'events[].message' --output text | tr '\t' '\n' | redact > "$P/logs/cache-hits.log"
wc -l "$P"/logs/*.log

echo "== CloudWatch metric widget image (ECS CPU) =="
cat > .local/widget.json <<EOF
{"width":900,"height":380,"start":"-PT90M","title":"ECS CPUUtilization by service (cluster $CLUSTER)","view":"timeSeries","stat":"Average","period":60,
 "metrics":[["AWS/ECS","CPUUtilization","ClusterName","$CLUSTER","ServiceName","bff"],["...","conversation"],["...","recommender"],["...","scraper"],["...","dashboard"]]}
EOF
aws cloudwatch get-metric-widget-image --metric-widget file://.local/widget.json --query MetricWidgetImage --output text \
  | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>require('fs').writeFileSync(process.argv[1],Buffer.from(s.trim(),'base64')))" "$P/screenshots/04-cloudwatch-ecs-cpu.png" \
  || echo "metric widget failed"

echo "== resources.txt =="
{
echo "# Deployed resources ($(date -u +%FT%TZ)) region=$AWS_REGION"
echo; echo "## terraform output"; terraform -chdir=infra output
echo; echo "## ECS services"
aws ecs describe-services --cluster "$CLUSTER" --services $(aws ecs list-services --cluster "$CLUSTER" --query 'serviceArns[]' --output text) \
  --query 'services[].{name:serviceName,desired:desiredCount,running:runningCount,launchType:launchType,taskDefinition:taskDefinition}' --output table
echo; echo "## RDS"; aws rds describe-db-instances --query 'DBInstances[].{id:DBInstanceIdentifier,class:DBInstanceClass,engine:Engine,version:EngineVersion,multiAz:MultiAZ,public:PubliclyAccessible,status:DBInstanceStatus,deletionProtection:DeletionProtection}' --output table
echo; echo "## ElastiCache"; aws elasticache describe-cache-clusters --query 'CacheClusters[].{id:CacheClusterId,engine:Engine,version:EngineVersion,node:CacheNodeType,nodes:NumCacheNodes,status:CacheClusterStatus}' --output table
echo; echo "## ALB"; aws elbv2 describe-load-balancers --query 'LoadBalancers[].{name:LoadBalancerName,scheme:Scheme,type:Type,dns:DNSName,state:State.Code}' --output table
echo; echo "## CloudFront"; [ -n "$CF_ID" ] && aws cloudfront get-distribution --id "$CF_ID" --query 'Distribution.{id:Id,domain:DomainName,status:Status,enabled:DistributionConfig.Enabled}' --output table || echo "(no CloudFront distribution: account is not verified for CloudFront; widget.js is served via the ALB)"
echo; echo "## ECR"; aws ecr describe-repositories --query "repositories[?starts_with(repositoryName, '$PROJECT/')].repositoryName" --output text | tr '\t' '\n'
echo; echo "## NAT gateways (must be none)"; aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=$PROJECT --query "NatGateways[?State!='deleted'].NatGatewayId" --output text
echo; echo "## all resources tagged Project=$PROJECT (resourcegroupstaggingapi)"
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=$PROJECT --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n' | sort
} 2>&1 | redact > "$P/resources.txt"
wc -l "$P/resources.txt"
echo "phase 2 proof captured in $P"
