#!/usr/bin/env bash
set -euo pipefail

# Defaults (override via flags)
NAME="file-tracker"
REGION="${AWS_REGION:-eu-central-1}"
# For SFN Local use 4566; for LocalStack Pro SFN use 4566
ENDPOINT="${ENDPOINT:-http://localhost:4566}"
ROLE_ARN=""
LAMBDA_ARN=""

usage() {
  cat <<EOF
Usage: $0 --lambda-arn <lambda_arn> --role-arn <iam_role_arn> [--name file-tracker] [--region eu-central-1] [--endpoint http://localhost:4566]

Required:
  --lambda-arn   ARN of the Lambda to invoke (e.g., arn:aws:lambda:eu-central-1:000000000000:function:ddb-writer)
  --role-arn     IAM role ARN for the state machine (SFN Local accepts any)

Optional:
  --name         State machine name (default: file-tracker)
  --region       AWS region (default: env AWS_REGION or eu-central-1)
  --endpoint     Step Functions endpoint (default: http://localhost:4566 for SFN Local)
                  Use http://localhost:4566 if you're targeting LocalStack Pro SFN.
EOF
  exit 1
}

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --lambda-arn)   LAMBDA_ARN="$2"; shift 2;;
    --role-arn)     ROLE_ARN="$2";   shift 2;;
    --name)         NAME="$2";       shift 2;;
    --region)       REGION="$2";     shift 2;;
    --endpoint)     ENDPOINT="$2";   shift 2;;
    -h|--help)      usage;;
    *) echo "Unknown arg: $1"; usage;;
  esac
done

[[ -z "$LAMBDA_ARN" || -z "$ROLE_ARN" ]] && usage

# Build the ASL definition file (SFN Local / LocalStack-friendly)
# IMPORTANT: pass input straight through -> Payload.$ = "$"
DEF_FILE="$(mktemp)"
cat > "$DEF_FILE" <<JSON
{
  "Comment": "Track uploaded file in DynamoDB with error handling",
  "Version": "1.0",
  "StartAt": "WriteToDynamoDB",
  "States": {
    "WriteToDynamoDB": {
      "Type": "Task",
      "Resource": "arn:aws:states:::lambda:invoke",
      "Parameters": {
        "FunctionName": "${LAMBDA_ARN}",
        "Payload.\$": "\$"
      },
      "Retry": [
        {
          "ErrorEquals": [
            "Lambda.ServiceException",
            "Lambda.AWSLambdaException",
            "Lambda.SdkClientException"
          ],
          "IntervalSeconds": 2,
          "MaxAttempts": 3,
          "BackoffRate": 2.0
        }
      ],
      "Catch": [
        { "ErrorEquals": ["States.ALL"], "Next": "NotifyFailure" }
      ],
      "End": true
    },
    "NotifyFailure": {
      "Type": "Fail",
      "Cause": "DynamoDB write failed"
    }
  }
}
JSON

# Helper: try to get existing ARN by name
get_existing_arn() {
  aws --endpoint-url "$ENDPOINT" stepfunctions list-state-machines \
    --region "$REGION" \
    --query "stateMachines[?name=='${NAME}'].stateMachineArn | [0]" \
    --output text 2>/dev/null || echo "NONE"
}

EXISTING_ARN="$(get_existing_arn)"

if [[ "$EXISTING_ARN" == "NONE" || "$EXISTING_ARN" == "None" ]]; then
  echo "Creating state machine '${NAME}' at $ENDPOINT ..."
  aws --endpoint-url "$ENDPOINT" stepfunctions create-state-machine \
    --region "$REGION" \
    --name "$NAME" \
    --role-arn "$ROLE_ARN" \
    --definition "file://$DEF_FILE" >/dev/null
  echo "Created."
else
  echo "Updating state machine '${NAME}' (${EXISTING_ARN}) at $ENDPOINT ..."
  aws --endpoint-url "$ENDPOINT" stepfunctions update-state-machine \
    --region "$REGION" \
    --state-machine-arn "$EXISTING_ARN" \
    --definition "file://$DEF_FILE" >/dev/null
  echo "Updated."
fi

rm -f "$DEF_FILE"
echo "Done."
