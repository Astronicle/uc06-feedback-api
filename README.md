# UC06: Serverless Student Feedback API with Canary Releases

## Problem and requirements
A student course-feedback API needs frequent updates with low risk. It must create, read, update and delete feedback, run without servers, send a new version to 10% of traffic first, and roll back automatically on errors.

## Architecture
```mermaid
flowchart TB
  client[Client] -->|HTTPS| api[API Gateway]
  api --> alias[Lambda alias live]
  subgraph vpc[VPC 10.0.0.0/16, no internet or NAT gateway]
    subgraph aza[AZ a: private subnet 10.0.1.0/24]
      eni1[Lambda network interface]
    end
    subgraph azb[AZ b: private subnet 10.0.2.0/24]
      eni2[Lambda network interface]
    end
    gw[DynamoDB gateway endpoint]
  end
  alias --- eni1 & eni2
  eni1 & eni2 --> gw --> db[(DynamoDB)]
  events[EventBridge every 5 min] --> alias
  alias --> cw[CloudWatch logs, metrics, alarms]
  cw --> sns[SNS email]
  cw -->|alarm| cd[CodeDeploy rollback]
  gh[GitHub main] --> cp[CodePipeline] --> cb[CodeBuild] --> cfn[CloudFormation dev then prod] --> cd2[CodeDeploy traffic shift] --> alias
```

## Well-Architected mapping
| Pillar | How it is met | Why this choice |
| --- | --- | --- |
| Operational excellence | All infrastructure in code, automated pipeline, dashboard | Repeatable releases |
| Security | Scoped function role, private subnets, restricted egress, encryption, scanning | Limits what a fault or attacker can reach |
| Reliability | Lambda and DynamoDB across multiple AZs, alarm-based rollback | No single server to fail |
| Performance efficiency | Lambda scales per request | Suits bursty feedback traffic |
| Cost optimization | Pay per use, 128 MB function, 7-day log retention | Near idle most of the time |
| Sustainability | No idle servers | Compute runs only on demand |

## Setup, deploy, destroy
Prerequisites: AWS CLI 2.32+, SAM CLI, Python 3.13, Git, a GitHub connection in CodeConnections.

Run `./setup.sh` once (later releases happen on merge to `main`), and `./destroy.sh` to remove everything. The equivalent deploy command is:

    aws cloudformation deploy --stack-name feedback-pipeline --template-file pipeline.yaml \
      --capabilities CAPABILITY_IAM --parameter-overrides GitHubRepo=OWNER/REPO \
      ConnectionArn=ARN AlarmEmail=EMAIL DynamoDbPrefixListId=PL-ID AdminTokenHash=HASH \
      --tags Project=UC06

Destroy, in this order: delete stacks `feedback-prod` and `feedback-dev`, empty the artifact bucket, then delete `feedback-pipeline`.

## Run tests locally
    pip install boto3 pytest && python -m pytest -q

## API
| Method | Path | Access |
| --- | --- | --- |
| GET | /health | Public |
| GET, POST | /feedback | Public |
| GET | /feedback/{id} | Public |
| PUT, DELETE | /feedback/{id} | `x-admin-token` header |

## Release and rollback demo
1. Change `VERSION` in `src/app.py`, open a pull request and merge it.
2. Prod shifts 10% of traffic, then the rest after 5 minutes.
3. A release that raises errors trips the Lambda `Errors` alarm and CodeDeploy returns traffic to the previous version.

## Branching
Work on `feature/*` branches, review through pull requests, merge to `main`. Only `main` triggers the pipeline.

## Design trade-offs
- Serverless has cold starts, but no servers to manage.
- Canary is slower than all-at-once, but a bad release reaches fewer users.
- The VPC is not needed for the API to work; it restricts the function's outbound traffic.
- `Scan` is fine at demo scale; larger data needs pagination and indexes.

## Limitations
- No student login; Amazon Cognito would be next.
- The deploy role uses wildcards for some actions.
- No API access logs, VPC flow logs or customer-managed KMS keys.

## Team contributions
| Member | Roll no. | Work |
| --- | --- | --- |
| TODO | TODO | TODO |
