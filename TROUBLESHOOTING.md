# Troubleshooting a Landing Zone

[Architecture](README.md#architecture) · [Profile examples](EXAMPLES.md)

These AWS CLI checks are read-only. Replace the profile names and sample identifiers with your own. Run Terraform output commands in the state that owns the lab. Confirm identity, Region and time window before interpreting missing results.

## An Account Appears Unaffected by the SCP

```sh
export AWS_PROFILE=management
aws sts get-caller-identity
aws organizations list-parents --child-id 333333333333
ou=$(terraform output -json ou_ids | jq -r .Workloads)
aws organizations list-policies-for-target --target-id "$ou" --filter SERVICE_CONTROL_POLICY
```

Compare the actual parent with the intended OU. For nested accounts, trace each parent up to the root and review attached policies at every level. The second command reports placement. The final command lists direct attachments. Neither by itself describes effective permissions. Review any move through the organization owner.

## A Member Role Cannot Be Assumed

Check that the account belongs to the expected organization and that the member role name matches the configured value. Verify the calling principal’s permission to assume that role and the target role’s trust policy. Review inherited restrictions before changing permissions. After a partial apply, refresh credentials and run a new plan with the original IDs and state.

## A Trail Exists but the Archive Is Empty

```sh
trail=$(terraform output -raw trail_arn)
aws cloudtrail get-trail-status --name "$trail" --profile management --region us-east-1
```

Use the trail’s home Region. If the output is absent, check whether the organization already manages its own trail. Inspect IsLogging, LatestDeliveryTime and LatestDeliveryError. Compare the actual trail ARN with the bucket and KMS policies, then check the organization ID prefix in S3. Validate a delivered object using the intended reviewer’s access.

## Configuration History Is Missing

```sh
aws configservice describe-configuration-recorder-status --profile workload --region us-east-1
aws configservice describe-delivery-channel-status --profile workload --region us-east-1
```

An empty recorder list calls for an ownership check with the Control Tower administrator. For a stopped recorder, inspect the last error and delivery role. Check the resource type against recording scope. The Restricted SCP cannot start a recorder.

## The Private Subnets Cannot Reach the Hub

```sh
hub=$(terraform output -raw transit_gateway_id)
aws ec2 describe-transit-gateway-attachments --profile network --region us-east-1 \
  --filters "Name=transit-gateway-id,Values=$hub"
```

An empty attachment list is expected at initial deployment. For separately connected networks, compare the approved attachment, route table association, destination and return route. Keep unrelated segments isolated.

## Cleanup Stops at the Key or OU

Pause the change. Check for enrolled accounts, child OUs, Control Tower registration and external dependencies. Have the archive owner confirm retention, decryption and replacement logging. Follow the [teardown guidance](README.md#cost-and-teardown) before replanning. Preserve the original state and deployment roles.
