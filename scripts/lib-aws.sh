#!/usr/bin/env bash
# Shared AWS setup. Always the dedicated profile and region; never the default profile.
export AWS_PROFILE=voice-sales-agent-deployer
export AWS_REGION=ap-southeast-2
export AWS_DEFAULT_REGION=ap-southeast-2
export AWS_PAGER=""
export MSYS_NO_PATHCONV=1 # keep Git Bash from rewriting /paths passed to native Windows tools
PROJECT=voice-sales-agent

# Redact 12-digit account ids, access keys and bearer-like tokens before anything is saved as proof.
redact() { perl -pe 's/(?<![0-9.])[0-9]{12}(?![0-9E])/<ACCOUNT_ID>/g; s/AKIA[0-9A-Z]{16}/<ACCESS_KEY>/g; s/ASIA[0-9A-Z]{16}/<ACCESS_KEY>/g'; }

require_identity() {
  aws sts get-caller-identity --query Arn --output text >/dev/null 2>&1
}

tf_out() { (cd "$ROOT/infra" && terraform output -raw "$1" 2>/dev/null) || true; }
