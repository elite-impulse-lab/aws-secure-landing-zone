# Compare the Three Profiles

[Architecture](README.md#architecture) · [Troubleshooting](TROUBLESHOOTING.md)

Run `make check` first. It uses mock providers. The plans below read real AWS metadata and require the [sandbox prerequisites](README.md#prepare-a-sandbox). The sample IDs are fictional.

For a fair comparison, start with empty state and no auto-loaded variable files. Copy one block into a local file named `trial.tfvars`, substitute your account IDs, and run these commands from the project root.

```sh
aws sts get-caller-identity
terraform init
terraform plan -var-file=trial.tfvars
```

Compare plans before applying anything. Use separate states and unique prefixes for independent deployments. Changing profiles in a populated state may propose deletions. Never switch account IDs to repurpose existing state.

| Example | Expected additions from empty state | What to inspect |
| --- | ---: | --- |
| Foundation | 5 | Three empty OUs, one SCP, one attachment |
| Enterprise with spoke | 13 | Four OUs, one SCP, two attachments, a hub, two route tables, a VPC and two subnets |
| Regulated with trail | 21 | Five OUs, two SCPs, four attachments, a hub, three route tables and six audit resources |

## Foundation

```hcl
management_account_id = "111111111111"
profile               = "foundation"
prefix                = "labf"
```

Confirm only Workloads receives the baseline. A newly created OU has no workload accounts. Use the management account to verify which accounts the administrator has placed there.

## Enterprise With a Private Spoke

```hcl
management_account_id = "111111111111"
network_account_id    = "222222222222"
workload_account_id   = "333333333333"
profile               = "enterprise"
prefix                = "labe"
region                = "us-east-1"
```

Confirm both member roles exist and 10.48.0.0/16 is available. Expect two /24 subnets with public IP assignment off. The network team must approve sharing, attachments and both directions of routing separately.

## Regulated With an Organization Trail

```hcl
management_account_id = "111111111111"
network_account_id    = "222222222222"
profile               = "regulated"
prefix                = "labr"
region                = "us-east-1"
create_trail          = true
```

Use this example only where a new trail is appropriate. Review the [archive retention and teardown constraints](README.md#cost-and-teardown) first. The second SCP protects recording in Restricted. This example leaves recorder creation with the existing service owner.

### Optional Workload Recording

Append this block only in a fresh workload Region after preparing the Config role and bucket. It adds six resources including the VPC, two subnets, recorder, channel and recorder status.

```hcl
workload_account_id = "333333333333"
config_delivery = {
  bucket   = "replace-with-your-config-bucket"
  role_arn = "arn:aws:iam::333333333333:role/ConfigRecorder"
}
```

Check delivery before onboarding an account into Restricted. Separately enabling `enable_member_security` adds a GuardDuty detector, Security Hub account and standards subscription. Review regional ownership before enabling these services.
