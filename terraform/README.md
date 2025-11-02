## Architecture Overview

**Goal:**  
Track file uploads to an S3 bucket, store file metadata in DynamoDB, and automatically audit AWS resources to ensure encryption compliance.  
All components are deployed locally using [LocalStack](https://github.com/localstack/localstack).

### Components

| Component                       | Purpose | Key Decisions                                                                                                                                                                                                                           |
|---------------------------------|----------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **S3 Bucket (`uploads`)**       | Stores uploaded files and triggers the workflow. | - Encrypted with **SSE-KMS**.<br>- Bucket policy enforces **HTTPS only**.<br>- Lifecycle rule deletes objects after **90 days**.<br>- Public Access fully blocked.                          |
| **Lambda: DDB Writer**          | Triggered by S3 events; records metadata in DynamoDB. | - Error handling and structured logging.<br>- IAM restricted to `dynamodb:PutItem` on a single table.                                                                                                                                   |
| **DynamoDB Table (`Files`)**    | Stores metadata: `Filename` and `Upload Timestamp`. | - Encrypted with **SSE-KMS** (same CMK as S3).<br>- Designed with `Filename` as partition key and `Upload Timestamp` as sort key to support multiple uploads per file.<br>- PAY_PER_REQUEST billing for simplicity and cost-efficiency. |
| **Lambda: Security Audit**      | Periodic audit of encryption compliance. | - Lists all S3 buckets and DynamoDB tables.<br>- Checks for missing or disabled encryption.<br>- Publishes a consolidated alert to SNS.<br>- IAM least-privilege: read-only actions + SNS publish.                                      |
| **SNS Topic (`security-alerts`)** | Notification channel for security team. | - Encrypted with the same **CMK**.<br>- Ensures alerts remain confidential.<br>- Used by the audit Lambda only.                                                                                                                         |
| **KMS Key**                     | Central CMK for all data encryption. | - Used across **S3**, **DynamoDB**, and **SNS**.<br>- Key rotation enabled for long-term security.                                                                                                                                      |
| **IAM Roles**                   | Granular permissions for each Lambda. | - One role per Lambda (writer, audit).<br>- Each has its own minimal policy.<br>- Common policy for CloudWatch Logs only.                                                                                                               |
| **CloudWatch Event Rule**       | Triggers the Security Audit Lambda on a fixed schedule. | - Runs every 5 min.<br>- - Uses EventBridge → Lambda invocation.<br>                                                                                                                                 |
---

## Security Design

1. **Encryption Everywhere**
    - DynamoDB: Server-Side Encryption with CMK.
    - SNS: Encrypted with CMK.
    - KMS key rotation enabled.

2. **Data-in-Transit Protection**
    - Bucket policy denies any non-TLS requests (`aws:SecureTransport=false`).

3. **Least-Privilege IAM**
    - Each Lambda and service role limited to its required actions and resources.
    - No wildcard (`*`) resources where not absolutely necessary.

4. **Public Access Prevention**
    - S3 `PublicAccessBlock` ensures no public ACLs or policies.
    - All access is internal and controlled by IAM.

5. **Audit & Alerts**
    - Security-audit Lambda runs periodically (via EventBridge rule).
    - Alerts sent to the SNS topic if any resource is unencrypted.

---

## Error Handling & Logging

- **Lambda Functions** use try/except blocks and structured JSON logging.
- **DDB Writer** raises clear exceptions for validation and write failures.
- **Security Audit** aggregates all issues into a single SNS alert to reduce noise.

---

## Testing Strategy

- **Unit tests** (via `pytest` + `moto`) validate:
    - DynamoDB write behavior.
    - S3 event parsing logic.
    - Audit Lambda’s encryption check and SNS publishing.
- Tests are designed to run fully in LocalStack.

---
## LocalStack + Terraform: Lessons & Adjustments

### Provider Pinning (OpenTofu Compatibility)

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      # Use this with OpenTofu; if using Terraform CLI, switch to "hashicorp/aws"
      source  = "registry.opentofu.org/hashicorp/aws"
      version = "= 5.66.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.4.0"
    }
  }
}
```

#### Correct Registry for OpenTofu
OpenTofu uses its own provider registry — **registry.opentofu.org** — rather than **registry.terraform.io**.

#### Reproducible Local Runs
The AWS provider version **5.66.0** is validated and stable with LocalStack’s current API coverage. 

---

### Step Function Script

**Note:** The Step Functions provisioning was failing created directly through OpenTofu (tofu apply) due to LocalStack’s ValidateStateMachineDefinition API timing out.
This script is used to create the step functions as last step of the local deployment.

```bash
chmod +x scripts/create_state_machine.sh

export AWS_ACCESS_KEY_ID=foobar
export AWS_SECRET_ACCESS_KEY=foobar
export AWS_REGION=eu-central-1

./scripts/create_state_machine.sh \
  --lambda-arn arn:aws:lambda:eu-central-1:000000000000:function:ddb-writer \
  --role-arn arn:aws:iam::000000000000:role/sfn-exec-role
```

---

### Result
- Terraform/OpenTofu applies cleanly in LocalStack (no provider or port issues).
- S3 events correctly trigger the DynamoDB writer Lambda.
- SNS notifications and encryption checks run consistently.

---

### Key Takeaway
LocalStack is a powerful simulation but **not a full AWS replacement**.

---
### Testing

export AWS_ACCESS_KEY_ID=foobar
export AWS_SECRET_ACCESS_KEY=foobar
export AWS_REGION=eu-central-1

#### Define LocalStack endpoint shortcut
```bash
LS=http://localhost:4566
```
#### Create test file and upload it to s3 bucket
```bash
echo "hello" > sample.txt
aws --endpoint-url $LS s3 cp sample.txt s3://uploads-bucket/
```
#### List files in the uploads bucket
```bash
aws --endpoint-url $LS s3 ls s3://uploads-bucket/
```
#### Scan DynamoDB
```bash
aws --endpoint-url $LS dynamodb scan --table-name Files
```
#### List State machines
```bash
aws --endpoint-url  $LS stepfunctions list-state-machines
```
---
### Run Python Tests

Tests are designed to run locally, without AWS.

```bash
pytest -q
```