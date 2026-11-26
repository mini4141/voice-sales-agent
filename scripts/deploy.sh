#!/usr/bin/env bash
# Phase 2: deploy the stack to AWS from this PC.
#   1 terraform apply (ECR first so images can be pushed)   2 build + push images   3 full apply
#   4 publish widget.js to S3/CloudFront                    5 wait for the stack     6 cloud Playwright run
# Migrations run when the BFF container starts (bin/docker-entrypoint), the equivalent of a one-off db:migrate task.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. scripts/lib-aws.sh

if ! require_identity; then
  { echo "AWS BLOCKED: 'aws sts get-caller-identity --profile $AWS_PROFILE' failed on $(date -u +%F). Phase 2 not run."; echo; cat PROGRESS.md; } > .local/PROGRESS.new
  mv .local/PROGRESS.new PROGRESS.md
  echo "AWS credentials unusable; wrote the reason at the top of PROGRESS.md"; exit 1
fi
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com"
TAG=${IMAGE_TAG:-cloud}
# Bedrock availability probe: when the account cannot invoke models, finish the showcase with the mock providers (CLAUDE.md section 11).
MODEL_ID=${BEDROCK_MODEL_ID:-au.anthropic.claude-haiku-5-5}
printf '[{"role":"user","content":[{"text":"hi"}]}]' > .local/probe.json
if [ -z "${LLM_PROVIDER_CLOUD:-}" ]; then
  if aws bedrock-runtime converse --model-id "$MODEL_ID" --messages file://.local/probe.json --inference-config '{"maxTokens":5}' >/dev/null 2>&1; then
    LLM_PROVIDER_CLOUD=bedrock; EMBED_PROVIDER_CLOUD=bedrock
  else
    LLM_PROVIDER_CLOUD=mock; EMBED_PROVIDER_CLOUD=hash
    echo "Bedrock Converse is not allowed for this account (model $MODEL_ID): deploying with LLM_PROVIDER=mock, EMBED_PROVIDER=hash"
  fi
fi
EMBED_PROVIDER_CLOUD=${EMBED_PROVIDER_CLOUD:-hash}
TFVARS=(-var "llm_provider=$LLM_PROVIDER_CLOUD" -var "embed_provider=$EMBED_PROVIDER_CLOUD" -var "image_tag=$TAG")
[ -z "${BEDROCK_MODEL_ID:-}" ] || TFVARS+=(-var "bedrock_model_id=$BEDROCK_MODEL_ID")
[ "${ENABLE_CDN:-}" != false ] || TFVARS+=(-var "enable_cdn=false") # skip the CloudFront attempt on accounts that are not verified for it

echo "== 1/6 terraform init + ECR repositories =="
terraform -chdir=infra init -input=false >/dev/null
terraform -chdir=infra apply -input=false -auto-approve -target=aws_ecr_repository.repo -target=aws_cloudfront_origin_access_control.widget "${TFVARS[@]}" | tail -3

echo "== 2/6 build and push images (linux/amd64) =="
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
push() { # name, then docker build args
  local name=$1; shift
  docker build --platform linux/amd64 -t "$REGISTRY/$PROJECT/$name:$TAG" "$@"
  docker push "$REGISTRY/$PROJECT/$name:$TAG" | tail -1
}
for s in scraper recommender conversation; do push "$s" --build-arg SERVICE="$s" services; done
push bff bff
push dashboard --build-arg BASE_PATH=/dashboard web/dashboard
push demo-shop -f mocks/demo-shop/Dockerfile .
push mock-shopify -f mocks/shopify/Dockerfile .
push otel-collector -f observability/Dockerfile.adot .

echo "== 3/6 terraform apply (full stack; RDS + ElastiCache + CloudFront take several minutes) =="
# CloudFront may be unavailable for new accounts ("account must be verified"): fall back to serving widget.js through the ALB.
terraform -chdir=infra apply -input=false -auto-approve "${TFVARS[@]}" 2>&1 | tee .local/tf-apply.log | tail -15
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  if grep -q "must be verified before you can add new CloudFront" .local/tf-apply.log; then
    echo "CloudFront is not available for this account; re-applying with enable_cdn=false (widget.js served via the ALB)"
    TFVARS+=(-var "enable_cdn=false")
    terraform -chdir=infra apply -input=false -auto-approve "${TFVARS[@]}" | tail -15
  else
    echo "terraform apply failed"; exit 1
  fi
fi
ALB=$(tf_out alb_url); BUCKET=$(tf_out widget_bucket); CDN=$(tf_out widget_cdn_url); CLUSTER=$(tf_out cluster)

echo "== 4/6 publish widget.js to S3 (served by CloudFront) =="
(cd web/widget && pnpm install --frozen-lockfile >/dev/null && pnpm build >/dev/null)
aws s3 cp web/widget/dist/widget.js "s3://$BUCKET/widget.js" --content-type application/javascript --cache-control no-cache >/dev/null

echo "== 5/6 wait for services =="
aws ecs wait services-stable --cluster "$CLUSTER" --services bff dashboard demo-shop scraper recommender conversation mock-shopify otel-collector
for i in $(seq 1 60); do
  curl -fs "$ALB/healthz" >/dev/null && curl -fs -o /dev/null "$ALB/dashboard/login" && curl -fs -o /dev/null "$ALB/shop/index.html" && curl -fs -o /dev/null "$CDN" && break
  sleep 5
done
curl -fs "$ALB/healthz"; echo

echo "== 6/6 cloud Playwright (demo story + voice) with LLM_PROVIDER=$LLM_PROVIDER_CLOUD =="
P=proof/phase2-cloud
mkdir -p "$P/screenshots/raw" "$P/tests" "$P/logs"
set +e
(cd e2e && pnpm install --frozen-lockfile >/dev/null && pnpm exec playwright install chromium >/dev/null \
  && DASHBOARD_URL="$ALB/dashboard" SHOP_URL="$ALB/shop" CRAWL_URL="http://demo-shop.vsa.local/" REAL_LLM=$([ "$LLM_PROVIDER_CLOUD" = bedrock ] && echo 1 || echo 0) \
     SHOTS_DIR="../$P/screenshots/raw" PROOF_DIR="../$P" pnpm exec playwright test demo-story.spec.ts) 2>&1 | redact | tee "$P/tests/playwright-cloud.log"
RC=${PIPESTATUS[0]}
set -e
rm -rf "$P/tests/playwright-cloud" && mkdir -p "$P/tests/playwright-cloud"
mv "$P/tests/playwright-report" "$P/tests/playwright-junit.xml" "$P/tests/playwright-cloud/" 2>/dev/null || true
echo "deployed: $ALB/dashboard  (playwright exit $RC)"
exit "$RC"
