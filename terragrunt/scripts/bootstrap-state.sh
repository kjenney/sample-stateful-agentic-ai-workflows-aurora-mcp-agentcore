#!/usr/bin/env bash
# Creates the Terraform state bucket for the Meridian Terragrunt stack.
# Usage: MERIDIAN_TF_STATE_BUCKET=<unique-name> AWS_REGION=<region> ./scripts/bootstrap-state.sh
set -euo pipefail

BUCKET="${MERIDIAN_TF_STATE_BUCKET:?set MERIDIAN_TF_STATE_BUCKET to a globally unique bucket name}"
REGION="${AWS_REGION:-us-east-1}"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
KMS_ALIAS="alias/meridian-tfstate"

echo "Creating state bucket ${BUCKET} in ${REGION} (account ${ACCOUNT_ID})..."

# The bucket key: KMS key for server-side encryption.
KMS_KEY_ID="$(aws kms create-key \
  --description 'Meridian Terragrunt state bucket encryption' \
  --query 'KeyMetadata.KeyId' --output text)"
aws kms create-alias --alias-name "${KMS_ALIAS}" --target-key-id "${KMS_KEY_ID}" >/dev/null

aws s3api create-bucket \
  --bucket "${BUCKET}" \
  --region "${REGION}" \
  $([ "${REGION}" = "us-east-1" ] || echo "--create-bucket-configuration LocationConstraint=${REGION}")

aws s3api put-bucket-encryption \
  --bucket "${BUCKET}" \
  --server-side-encryption-configuration "{
    \"Rules\": [{
      \"ApplyServerSideEncryptionByDefault\": {
        \"SSEAlgorithm\": \"aws:kms\",
        \"KMSMasterKeyID\": \"${KMS_KEY_ID}\"
      },
      \"BucketKeyEnabled\": true
    }]
  }"

aws s3api put-bucket-versioning \
  --bucket "${BUCKET}" \
  --versioning-configuration Status=Enabled

aws s3api put-public-access-block \
  --bucket "${BUCKET}" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# S3-native state locking (Terraform >= 1.6 use_lockfile) needs no DynamoDB
# table; the bucket's versioning above is what makes conditional writes work.

cat <<EOF

State bucket ready. Now:
  export MERIDIAN_TF_STATE_BUCKET=${BUCKET}
  export AWS_REGION=${REGION}
  cd terragrunt/env/dev
  terragrunt run-all init
EOF