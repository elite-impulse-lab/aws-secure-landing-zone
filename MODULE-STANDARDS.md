# Terraform Module Standards

**Draft for Elite Impulse Lab** · First candidate — a private AWS VPC with two subnets

The first module should let a team reuse the network pattern in [network.tf](network.tf) without needing access to AWS Organizations. These are proposed conventions for the upcoming module library.

## Ownership and Interface

- Configure credentials, Regions, role assumption and state in the calling root. Pass the workload provider explicitly. Child modules declare provider requirements and a tested minimum version.
- Keep the VPC and its subnets together. The network account owns Transit Gateway resources and cross-account routing separately.
- Require a canonical private IPv4 CIDR and a map of subnet names to zone IDs and CIDRs. Validate containment, uniqueness, overlap and at least two distinct zones. Use stable map keys for resource addresses.
- Default public IP assignment to false. Keep internet access and cross-account attachments outside this module.
- Return the VPC ID and subnet IDs keyed by name. Document replacement behavior for CIDR and zone changes.

## Release Checklist

| Review | Evidence to attach |
| --- | --- |
| Interface | Typed inputs, descriptions, defaults, outputs and a minimal working caller |
| Safety | Negative tests for overlap and invalid zones, plus an assertion that public IP assignment is off |
| Stability | Reordering subnet keys preserves addresses. A second plan after deployment shows no unexpected changes |
| Cost | List chargeable dependencies and teardown order |
| Compatibility | State tested Terraform and provider versions and pin example callers to a release |
| Operations | Identify the owner, expected failure modes, rollback steps and retained resources |

## Change Policy

Run format, initialization, validation and mocked tests on every pull request without AWS credentials. Record any separately approved sandbox test with its Region, version, result and cleanup status. Distinguish mocked coverage from live verification in the release notes.

Use semantic versions. Publish a migration guide for breaking input, output or state address changes. When extracting the existing spoke, provide moved blocks and review an existing-state plan for unintended replacement before adoption.
