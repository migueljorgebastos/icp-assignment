import os
import json
import logging
import boto3
from botocore.exceptions import ClientError

TABLE = os.environ.get("DDB_TABLE", "Files")  # expects a table with PK: Filename (S), SK: UploadedAt (S)

def _client(service: str):
    host = os.environ.get("LOCALSTACK_HOSTNAME")
    endpoint = f"http://{host}:4566" if host else None
    return boto3.client(
        service,
        endpoint_url=endpoint,
        aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "foobar" if host else None),
        aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "foobar" if host else None),
        region_name=os.environ.get("AWS_REGION", "eu-central-1"),
    )

logging.basicConfig(level=logging.INFO)
log = logging.getLogger(__name__)
ddb = _client("dynamodb")


def handler(event, context):
    log.info("Incoming event: %s", json.dumps(event))

    try:
        filename = event["Filename"]
        uploaded_at = event.get("UploadTimestamp")
        if not isinstance(filename, str) or not isinstance(uploaded_at, str):
            raise ValueError("Filename and UploadedAt must be strings")
    except (KeyError, ValueError) as e:
        log.error("Validation error: %s", e)
        raise

    if not isinstance(uploaded_at, str):
        raise KeyError("Filename/UploadedAt missing or invalid")

    try:
        ddb.put_item(
            TableName=TABLE,
            Item={
                "Filename":   {"S": filename},     # partition key
                "UploadTimestamp": {"S": uploaded_at},  # sort key
            },
            # ensure we don't overwrite an existing version for the same (Filename, UploadedAt)
            ConditionExpression="attribute_not_exists(Filename) AND attribute_not_exists(UploadedAt)",
        )
        log.info("Wrote item to DynamoDB: %s @ %s", filename, uploaded_at)
        return {"ok": True}
    except ClientError:
        log.exception("DynamoDB write failed")
        raise
