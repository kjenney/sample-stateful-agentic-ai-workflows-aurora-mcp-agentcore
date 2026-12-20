# Meridian — Terragrunt provisioning

Terragrunt code that provisions the infrastructure of
[sample-stateful-agentic-ai-workflows-aurora-mcp-agentcore](https://github.com/aws-samples/sample-stateful-agentic-ai-workflows-aurora-mcp-agentcore)
("Meridian"): the Aurora PostgreSQL + pgvector cluster, the Cognito identity
stack, the two Bedrock AgentCore Runtimes with their governed MCP Gateway, the
tool Lambdas, and optionally the hosted web app.

The repo's own CDK apps are the source of truth for *what* gets built; this
tree reproduces them with Terraform + Terragrunt so the whole stack can be
planned, applied and destroyed as code.

```
terragrunt/
├── terragrunt.hcl              # root: S3 state backend (S3-native locking), generated provider block
├── env/dev/
│   ├── terragrunt.hcl          # environment inputs (env-var driven, no edits needed per account)
│   ├── network/                # VPC + two private subnets
│   ├── aurora/                 # Aurora PostgreSQL 18 Serverless v2 (Data API, writer + failover reader)
│   ├── identity/               # Cognito pool + SPA client + pre-token-generation trigger
│   ├── agentcore/              # 2 Runtimes, MCP Gateway, 11 targets (one per tool), Cedar policy engine, Memory, tool Lambdas
│   └── web/                    # optional: S3 + CloudFront frontend, ECS Express backend
└── modules/                    # the five Terraform modules
```

Dependency order (Terragrunt resolves it with `run-all`):
`network → aurora → identity → agentcore → web`.

## Prerequisites

- Terraform >= 1.6, Terragrunt >= 0.87, AWS CLI (for the state bootstrap and
  the frontend sync).
- An AWS account with credentials in the environment, and Bedrock model access
  for the chat model (`global.anthropic.claude-sonnet-5-5`), the embedding
  model (`cohere.embed-v4:0`) and the rerank model (`cohere.rerank-v3-5:0`)
  enabled in the target Region.
- A state bucket (created by the bootstrap script below).

## First-time setup

```bash
cd terragrunt
export AWS_REGION=us-east-1
export MERIDIAN_TF_STATE_BUCKET=meridian-tfstate-<your-unique-suffix>
./scripts/bootstrap-state.sh        # creates the versioned, encrypted bucket
```

## Apply order

```bash
cd terragrunt/env/dev
terragrunt run-all init
terragrunt run-all plan             # network first; see the reader-zone note
terragrunt run-all apply
```

`run-all` applies units in dependency order and keeps one state file per unit
under `MERIDIAN_TF_STATE_BUCKET`.

### First deployment: place the reader

The writer takes no availability zone (RDS places it), and the reader is
pinned to a zone you name. On a first deployment, check the two zones match
before committing to the reader's placement — the same three conditions the
repo's `OPERATIONS.md` preflight checks:

1. `terragrunt output -raw reader_instance_id` vs the writer's zone in the
   console (or `aws rds describe-db-instances --db-instance-identifier
   meridian-meridian-writer --query 'DBInstances[0].AvailabilityZone'`);
2. the reader's zone must offer `db.serverless`;
3. the zone must have one of the cluster's subnets.

If writer and reader land in the same zone, set `MERIDIAN_AURORA_READER_AZ`
to a different zone that satisfies all three and re-apply (changing a
*new* reader's zone replaces it; changing the *writer's* would too, which is
why the writer has no zone property).

## The data-plane scripts still run by hand

Terraform owns the *infrastructure*; the repo's Python scripts own the
*data-plane wiring* that needs a live cluster (they are idempotent and
re-runnable):

| Script | What it does | When |
| --- | --- | --- |
| `meridian/scripts/apply_migrations.py` | Applies the schema (`meridian/database/`) through the Data API | after aurora apply |
| `meridian/scripts/seed_cognito_users.py` | Creates the demo travelers in the pool | after identity apply |
| `meridian/scripts/provision_service_logins.py` | Creates the six service logins (DB users + Secrets Manager + managed policies) | after aurora apply |
| `meridian/scripts/provision_workflow_login.py` | Creates the `meridian_workflow` login | after aurora apply |
| `meridian/scripts/publish_gateway_parameters.py` | Writes `/meridian/aurora/{cluster_arn,secret_arn,database}` SSM parameters the holds Lambda reads | after agentcore apply |
| `meridian/scripts/sync_agentcore_env.py` | Pushes the deployed IDs into `meridian/.env` | last |

The agentcore unit reads the service-login secrets by deterministic name
(`meridian/aurora/<login>-login`) when their ARNs are not passed in, so run
the login scripts **before** the first agentcore apply — or export
`MERIDIAN_GATEWAY_SECRET_ARN`, `MERIDIAN_WORKFLOW_SECRET_ARN`,
`MERIDIAN_CATALOG_SECRET_ARN` explicitly.

## Runtime code artifacts

The two Runtimes take their Strands agent code as zips in S3 (the AgentCore
CLI normally packages them; here you upload them once):

```bash
# Concierge (from meridian/app/MeridianConcierge, or the CLI's bundle):
cd meridian/app/MeridianConcierge
zip -r /tmp/MeridianConcierge.zip .

# Workflow (from meridian/app/MeridianWorkflow):
cd meridian/app/MeridianWorkflow
zip -r /tmp/MeridianWorkflow.zip .

# Upload to the bucket the agentcore unit created:
aws s3 cp /tmp/MeridianConcierge.zip s3://<runtime-artifact-bucket>/MeridianConcierge/latest.zip
aws s3 cp /tmp/MeridianWorkflow.zip     s3://<runtime-artifact-bucket>/MeridianWorkflow/latest.zip
```

Set `concierge_container_uri` / `workflow_container_uri` instead to deploy
ECR images.

## Identity modes

`MERIDIAN_AGENTCORE_AUTH` selects the mode and must be identical across the
Runtimes, the Gateway and the holds Lambda (the unit enforces one value):

- **`iam`** (default) — trusted workload identity. Good for local
  exploration; the Cedar traveler-binding policy is not created.
- **`jwt`** — signed-in travelers. The Gateway and Runtimes verify Cognito
  access tokens with their own JWT authorizers, the pre-token trigger puts
  `traveler_id` in the token, and the `meridian_traveler_binding` Cedar policy
  pins each governed action to the caller's own traveler.

## Environment variables

Everything is overridable without editing files (see `env/dev/terragrunt.hcl`
for the full list). The most common:

| Variable | Default | Meaning |
| --- | --- | --- |
| `AWS_REGION` | `us-east-1` | target Region |
| `MERIDIAN_TF_STATE_BUCKET` | — | state bucket (required) |
| `MERIDIAN_NAME_PREFIX` | `meridian` | name prefix (cluster becomes `meridian-meridian`) |
| `MERIDIAN_VPC_CIDR` | `10.42.0.0/16` | VPC CIDR |
| `MERIDIAN_ENABLE_NAT` | `false` | NAT gateway for egress |
| `MERIDIAN_AURORA_ENGINE_VERSION` | `18.6` | Aurora PG version |
| `MERIDIAN_AURORA_READER_AZ` | `` | reader zone (empty = first subnet's zone) |
| `MERIDIAN_AURORA_MIN_ACU` / `MAX_ACU` | `1` / `16` | Serverless v2 capacity |
| `MERIDIAN_COGNITO_DOMAIN_PREFIX` | `meridian-dev` | hosted UI domain prefix |
| `MERIDIAN_AGENTCORE_AUTH` | `iam` | `iam` or `jwt` |
| `MERIDIAN_BEDROCK_MODEL_ID` | `global.anthropic.claude-sonnet-5-5` | Concierge chat model |
| `MERIDIAN_EMBEDDING_MODEL` / `MERIDIAN_RERANK_MODEL` | `cohere.embed-v4:0` / `cohere.rerank-v3-5:0` | retrieval models |
| `MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS` | `400000` | whole-trip default budget ($4,000) |
| `MERIDIAN_WEB_CREATE_BACKEND` | `false` | create the ECS Express backend |
| `MERIDIAN_BACKEND_IMAGE_URI` | `` | ECR image of the backend container |
| `TG_STATE_BACKEND` | `s3` | `local` for offline validation |

## Offline validation (no AWS account)

```bash
cd terragrunt/env/dev
TG_STATE_BACKEND=local terragrunt init        # in each unit, or run-all init
TG_STATE_BACKEND=local terragrunt validate    # in each unit
```

`validate` checks the HCL and provider schemas without credentials;
`plan`/`apply` need a real account (and the reader-zone check above).
All five units pass `terragrunt validate` on Terraform 1.13.4 /
Terragrunt 0.87.4 with the AWS provider 6.x (mock dependency outputs keep
the units resolvable before the upstream ones exist).

Note on the Gateway targets: the AWS provider allows exactly one
`tool_schema` block (one tool) per `aws_bedrockagentcore_gateway_target`,
so each of the catalog's six tools and the holds' five tools is its own
target resource; the gateway's SEMANTIC search merges them into one tool
listing. Tool names, descriptions and parameters are transcribed from each
Lambda's `tool-schema.json`.

## Destroying

```bash
# Aurora has deletion protection on:
terragrunt state list ... # or flip deletion_protection=false and re-apply
cd terragrunt/env/dev
terragrunt run-all destroy --order dependency-to-forward
```

The cluster's destroy takes a final snapshot (`<cluster>-final-<suffix>`);
the subnet group, security group and cluster parameter group are left in place
by design (they mirror the CDK stack's RETAIN policies).