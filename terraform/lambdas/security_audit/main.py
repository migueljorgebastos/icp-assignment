import os
import json
import logging
import boto3
from botocore.exceptions import ClientError

def _client(service):
    host = os.environ.get("LOCALSTACK_HOSTNAME", "localstack")  # fallback to 'localstack'
    endpoint = f"http://{host}:4566"
    return boto3.client(
        service,
        endpoint_url=endpoint,
        aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "foobar"),
        aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "foobar"),
        region_name=os.environ.get("AWS_REGION", "eu-central-1"),
    )

logging.basicConfig(level=logging.INFO)
log = logging.getLogger(__name__)

sns = _client("sns")
s3  = _client("s3")
ddb = _client("dynamodb")

TOPIC_ARN = TOPIC_ARN = os.environ["ALERT_TOPIC_ARN"]

def bucket_encrypted(name):
    try:
        s3.get_bucket_encryption(Bucket=name)
        return True
    except ClientError as e:
        log.warning("Bucket %s encryption check: %s", name, e)
        return False

def table_encrypted(name):
    try:
        desc = ddb.describe_table(TableName=name)["Table"]
        sse  = desc.get("SSEDescription", {}) or {}
        return sse.get("Status") == "ENABLED"
    except ClientError as e:
        log.warning("Table %s encryption check: %s", name, e)
        return False

def publish(findings):
    msg = json.dumps(findings, indent=2)
    sns.publish(TopicArn=TOPIC_ARN, Message=msg, Subject="Unencrypted resources found")

def handler(event, context):
    findings = {"unencrypted_buckets": [], "unencrypted_tables": []}

    for b in s3.list_buckets().get("Buckets", []):
        if not bucket_encrypted(b["Name"]):
            findings["unencrypted_buckets"].append(b["Name"])

    for t in ddb.list_tables().get("TableNames", []):
        if not table_encrypted(t):
            findings["unencrypted_tables"].append(t)

    if findings["unencrypted_buckets"] or findings["unencrypted_tables"]:
        log.info("Publishing findings: %s", findings)
        publish(findings)
    else:
        log.info("All resources appear encrypted.")

    return findings
