import os
import json
import time
import boto3

def _client(service):
    host = os.environ.get("LOCALSTACK_HOSTNAME", "localstack")
    endpoint = f"http://{host}:4566"
    return boto3.client(
        service,
        endpoint_url=endpoint,
        aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "foobar"),
        aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "foobar"),
        region_name=os.environ.get("AWS_REGION", "eu-central-1"),
    )

sfn = _client("stepfunctions")
SFN_ARN = "arn:aws:states:eu-central-1:000000000000:stateMachine:file-tracker"

def handler(event, context):
    records = event.get("Records", [])
    if not records:
        return {"status": "no-op"}

    r0 = records[0]
    bucket = r0["s3"]["bucket"]["name"]
    key = r0["s3"]["object"]["key"]
    ts = r0.get("eventTime") or time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())

    payload = {"Filename": key, "UploadTimestamp": ts, "Bucket": bucket}
    resp = sfn.start_execution(stateMachineArn=SFN_ARN, input=json.dumps(payload))
    return {"status": "started", "executionArn": resp.get("executionArn")}
