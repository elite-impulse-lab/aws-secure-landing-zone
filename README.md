# AWS Secure Landing Zone

**[Elite Impulse Lab](https://github.com/elite-impulse-lab) · Sonny Jay Zambrana**  
[Architecture](#architecture) · [Try It](#try-it) · [Operations](#operations) · [Elite Impulse](https://eliteimpulse.org)

Who can change a shared route, and who gets the call if it breaks connectivity? This Terraform lab gives platform teams a way to explore those decisions inside an existing AWS Organization. Start with empty organizational units (OUs), inspect the policies, then decide which accounts belong under them.

## Architecture

### Where Policies Apply

```mermaid
flowchart TD
  Root["Existing organization root"] --> S["Security OU"]
  Root --> I["Infrastructure OU"]
  Root --> W["Workloads OU"]
  Root --> B["Sandbox OU · Enterprise and Regulated"]
  Root --> R["Restricted OU · Regulated"]
  P["Baseline SCP"] -->|attached| W
  P -->|attached| B
  P -->|attached| R
  C["Recorder protection SCP"] -->|attached| R
```

Terraform creates empty OUs. Entering an account ID lets Terraform assume a role in that account. The organization administrator separately controls placement and should review inherited policies before a move.

### What Runs in Each Account

```mermaid
flowchart TD
  M["Management account"] -->|optional| T["Organization CloudTrail"]
  T -->|log objects| S["Versioned S3 archive"]
  K["Rotating KMS key"] -->|encryption| T
  M -.->|assume role| N["Network account"]
  N --> H["Transit Gateway"]
  H --> D["Separate route tables per segment"]
  M -.->|assume role| A["Workload account"]
  A --> V["Private VPC"]
  V --> Z["Two private subnets in separate zones"]
  A --> F["Optional Config recorder"]
  F --> E["Existing delivery bucket"]
  A --> G["Optional GuardDuty and Security Hub"]
```

Dashed arrows represent role assumption. The VPC and hub start disconnected. The CloudTrail archive lives in the management account and the Config delivery bucket is supplied separately.

[Read the Impulse Lab case study](https://eliteimpulse.org/impulse-lab/aws-secure-landing-zone) · [Compare example configurations](EXAMPLES.md) · [Troubleshoot a rollout](TROUBLESHOOTING.md) · [Draft Terraform module standards](MODULE-STANDARDS.md)

| Profile | What Terraform adds | Decision to review |
| --- | --- | --- |
| **Foundation** | Security, Infrastructure and Workloads OUs. Workloads gets a service control policy (SCP) denying organization exit and stopping or deleting trails. | Can the incident team still manage its own trails? |
| **Enterprise** | Foundation plus Sandbox with the baseline policy, a Transit Gateway in a separate account and two route tables. | Who approves connectivity between environments? |
| **Regulated** | Enterprise plus Restricted with both policies, a third route table and an SCP protecting the Config recorder and delivery channel. | Who verifies recording and reviews policy exceptions? |

Choose one profile per state. The following features are independent options.

- **Audit** — `create_trail = true` adds a multi-region organization management-event trail with log file validation, a rotating KMS key and versioned S3 storage. If an organization trail already exists, leave this false and verify coverage.
- **Identity** — Supply an existing IAM Identity Center instance ARN in its home Region to create a one-hour SecurityAudit permission set. The identity administrator assigns approved groups separately.
- **Workload** — Supply a workload account ID for an isolated 10.48.0.0/16 VPC with two private /24 subnets. Check address overlap first. The hub disables automatic acceptance, association and propagation. Sharing, attachments and routes require a separate connectivity decision.
- **AWS Config** — In a fresh workload Region, supply `config_delivery` as shown in the example. Prepare a Config recording role, allow the deployment role to pass it, and authorize delivery to the existing bucket. This starts a recorder for all supported resources including eligible global resources. Leave this unset for an existing recorder.
- **Detection** — Set `enable_member_security = true` only in a fresh workload Region with Config recording the resource types required by Security Hub. This enables GuardDuty and Security Hub with AWS Foundational Security Best Practices in that account and Region. Leave it off where a delegated administrator manages these services.

## Try It

### Test Without AWS Credentials

Install Terraform 1.9 or later in the 1.x series and Make. Provider installation needs internet access. The five plan tests use mocked AWS providers.

```sh
git clone https://github.com/elite-impulse-lab/aws-secure-landing-zone.git
cd aws-secure-landing-zone
make check
```

Start with the [profile examples](EXAMPLES.md) to compare the plans and their expected resource counts.

### Prepare a Sandbox

1. Use a commercial AWS test organization with all features, SCPs enabled and FullAWSAccess retained. Check existing OU names, SCP quotas and organization trails. Choose an unused prefix. This lab creates empty OUs and leaves existing account placement intact.
2. Use temporary credentials in the management account. Grant Organizations read, OU and SCP management permissions. For optional features, grant the relevant CloudTrail, S3, KMS or SSO administration permissions. Enable CloudTrail trusted access before creating an organization trail.
3. For member deployments, provision a role named `LandingZoneDeployment` in each selected account or set `member_role_name`. Trust only the deployment principal and allow it to assume those roles. Grant EC2 networking permissions in the applicable accounts and security service setup and service-linked role creation where needed.
4. For an existing Control Tower environment, keep its logging and Config resources under its ownership. Register the new OUs separately through [Control Tower](https://docs.aws.amazon.com/controltower/latest/userguide/importing-existing.html) after reviewing SCP interactions. Use Account Factory for enrollment. Control Tower installation and baseline ownership stay with the administrator.
5. Protect state before applying. Use local state only for a single-user disposable lab. For a team, configure an encrypted, versioned remote backend with locking and restricted access. Treat saved plans and state as sensitive.

### Plan and Apply

```sh
cp examples.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your own account IDs and profile.
aws sts get-caller-identity
aws organizations describe-organization
terraform init
terraform plan -out=review.tfplan
```

Confirm the account, Region and policy targets. Default Foundation should add three OUs, one policy and one attachment. Stop if the plan contains unexpected changes. To deploy the reviewed plan and inspect the Workloads attachment, use AWS CLI v2 and jq.

```sh
terraform apply review.tfplan
terraform output
ou=$(terraform output -json ou_ids | jq -r .Workloads)
aws organizations list-policies-for-target --target-id "$ou" --filter SERVICE_CONTROL_POLICY
terraform plan -detailed-exitcode
```

Expect the baseline policy in the list and exit code 0 on a settled plan. Code 2 indicates changes to investigate. Code 1 indicates an error.

## Operations

Use the [diagnostic guide](TROUBLESHOOTING.md) to check account placement, delivery and routing before changing a policy.

| Check | Expected result | If it fails |
| --- | --- | --- |
| CloudTrail and S3 | Active logging, recent log and digest files under the organization prefix | Check trusted access, source ARN, bucket and key policies |
| Network account | Separate route tables without automatic paths | Review route associations and propagation |
| Workload | Two private subnets in distinct zones | Check available zones, role trust and Region |
| Detection | Active detector, subscribed standard and fresh Config records | Check regional ownership and recorder coverage |
| SCP | Only intended OUs have the lab policy | Check policy types, quotas and parent policies |

### Cost and Teardown

Foundation with all options off adds no metered infrastructure. For connected networks, estimate attachment hours and processed GB. For optional services include KMS key months and requests, S3 versions and requests, additional CloudTrail copies, recording volume, security checks and analyzed events. Use the [AWS Pricing Calculator](https://calculator.aws/) with your Region and traffic assumptions. Logs accumulate until your retention process removes them.

Move test accounts out through the owning governance process and deregister managed OUs before cleanup. Remove external assignments, shares and attachments. Review `terraform plan -destroy -out=cleanup.tfplan` and apply that saved plan only after checking every deletion. Removing member security resources can stop monitoring. Keep the original provider IDs and roles available through cleanup.

**If you enabled the archive**, the KMS key blocks destruction and S3 refuses to delete a nonempty bucket. Preserve the key, bucket, access controls and policy together under a retained Terraform state before retiring the rest of the stack. Confirm replacement logging and test decryption before any handoff. Changing the prefix or disabling the trail can also trigger these protections.

### The Leadership Perspective

Before onboarding a team, have the platform owner demonstrate rollback, the security owner retrieve an audit record and the application owner explain the cost of an idle environment. If any answer depends on a single person, document the handoff before adding the next account.

For a regulated workload, the trail and digest checks can inform a review of NIST SP 800-53 AU-9, and permission-set assignments can inform AC-6. Collect actual delivery records, assignment reviews and exception approvals. The profile name describes a design exercise. Authorization and control effectiveness require separate assessment.
