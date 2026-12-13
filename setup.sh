#!/usr/bin/env bash
# Creates the GitHub connection and admin token, then deploys the pipeline stack.
# Safe to rerun: it reuses the connection and the values saved in ~/uc06.env.
set -euo pipefail
cd "$(dirname "$0")"
export AWS_REGION=ap-south-1
ENV_FILE="$HOME/uc06.env"
clean() { tr -d '\r'; }

for c in aws gh python; do command -v "$c" >/dev/null || { echo "Missing tool: $c"; exit 1; }; done
aws sts get-caller-identity >/dev/null || { echo "Run 'aws login' first."; exit 1; }

EMAIL=""; TOKEN=""
# shellcheck source=/dev/null
[ -f "$ENV_FILE" ] && source "$ENV_FILE"
[ -n "$EMAIL" ] || read -rp "Email for alarms: " EMAIL

REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner | clean)
gh api "repos/$REPO/contents/buildspec.yml?ref=main" >/dev/null || { echo "Push your code to main first."; exit 1; }

CONN=$(aws codeconnections list-connections --query "Connections[?ConnectionName=='uc06-github'].ConnectionArn | [0]" --output text | clean)
if [ "$CONN" = "None" ]; then
  CONN=$(aws codeconnections create-connection --provider-type GitHub --connection-name uc06-github --query ConnectionArn --output text | clean)
fi
until [ "$(aws codeconnections get-connection --connection-arn "$CONN" --query Connection.ConnectionStatus --output text | clean)" = "AVAILABLE" ]; do
  echo "Authorize 'uc06-github' in the console: Developer Tools > Settings > Connections > Update pending connection."
  read -rp "Press Enter when done. "
done

PL=$(aws ec2 describe-managed-prefix-lists --filters Name=prefix-list-name,Values=com.amazonaws.ap-south-1.dynamodb --query "PrefixLists[0].PrefixListId" --output text | clean)
[ -n "$TOKEN" ] || TOKEN=$(python -c "import secrets;print(secrets.token_urlsafe(32))" | clean)
HASH=$(python -c "import hashlib,sys;print(hashlib.sha256(sys.argv[1].encode()).hexdigest())" "$TOKEN" | clean)
(umask 077; for v in EMAIL REPO CONN PL TOKEN HASH; do printf '%s=%q\n' "$v" "${!v}"; done > "$ENV_FILE")

aws cloudformation deploy --stack-name feedback-pipeline \
  --template-file pipeline.yaml --capabilities CAPABILITY_IAM \
  --no-fail-on-empty-changeset \
  --parameter-overrides GitHubRepo="$REPO" ConnectionArn="$CONN" AlarmEmail="$EMAIL" \
    DynamoDbPrefixListId="$PL" AdminTokenHash="$HASH" \
  --tags Project=UC06

echo "Done. Confirm both SNS emails. Variables are saved in $ENV_FILE."
