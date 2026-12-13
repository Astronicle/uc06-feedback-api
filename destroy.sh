#!/usr/bin/env bash
# Deletes everything the project created, in the required order. Needs admin rights.
set -euo pipefail
export AWS_REGION=ap-south-1
ENV_FILE="$HOME/uc06.env"
clean() { tr -d '\r'; }
exists() { aws cloudformation describe-stacks --stack-name "$1" >/dev/null 2>&1; }
res() { aws cloudformation describe-stack-resources --stack-name feedback-pipeline --query "StackResources[?ResourceType=='$1'].PhysicalResourceId" --output text | clean; }

aws sts get-caller-identity >/dev/null || { echo "Run 'aws login' first."; exit 1; }
read -rp "Type 'destroy' to delete the whole project: " ANSWER
[ "$ANSWER" = "destroy" ] || { echo "Cancelled."; exit 1; }

for S in feedback-prod feedback-dev; do
  echo "Deleting $S (can take a while because of the VPC)..."
  aws cloudformation delete-stack --stack-name "$S"
  aws cloudformation wait stack-delete-complete --stack-name "$S"
done

if exists feedback-pipeline; then
  BUCKET=$(res AWS::S3::Bucket)
  PROJECT=$(res AWS::CodeBuild::Project)
  echo "Emptying $BUCKET..."
  for K in Versions DeleteMarkers; do
    aws s3api list-object-versions --bucket "$BUCKET" --query "${K}[].[Key,VersionId]" --output text | clean |
    while read -r KEY VER; do
      if [ "$KEY" != "None" ]; then
        aws s3api delete-object --bucket "$BUCKET" --key "$KEY" --version-id "$VER" >/dev/null
      fi
    done
  done
  aws cloudformation delete-stack --stack-name feedback-pipeline
  aws cloudformation wait stack-delete-complete --stack-name feedback-pipeline
  MSYS_NO_PATHCONV=1 aws logs delete-log-group --log-group-name "/aws/codebuild/$PROJECT" || echo "No build log group to delete."
fi

CONN=$(aws codeconnections list-connections --query "Connections[?ConnectionName=='uc06-github'].ConnectionArn | [0]" --output text | clean)
[ "$CONN" = "None" ] || aws codeconnections delete-connection --connection-arn "$CONN"
rm -f "$ENV_FILE"
echo "Cleanup complete. Check the CloudFormation console and take a screenshot."
