# Rules for AWS.
package terraform

deny contains sprintf("%s: the bucket needs a public access block with all four settings on.", [bucket.address]) if {
	some bucket in changes
	bucket.type == "aws_s3_bucket"
	not "delete" in bucket.change.actions
	not has_public_access_block(bucket)
}

has_public_access_block(bucket) if {
	some block in changes
	block.type == "aws_s3_bucket_public_access_block"
	module_of(block) == module_of(bucket)
	block.change.after.block_public_acls
	block.change.after.block_public_policy
	block.change.after.ignore_public_acls
	block.change.after.restrict_public_buckets
}

module_of(change) := object.get(change, "module_address", "")

deny contains sprintf("%s: a policy must not allow every action.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	allows_every_action(statement)
}

allows_every_action(statement) if "NotAction" in object.keys(statement)

allows_every_action(statement) if {
	some action in as_list(statement.Action)
	regex.match(`^([^:]*|[^:]*[*?][^:]*:.*|[^:]*:[*?]*)$`, action)
}

deny contains sprintf("%s: a policy must not allow everyone.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	allows_everyone(statement)
}

allows_everyone(statement) if statement.Principal == "*"

allows_everyone(statement) if statement.NotPrincipal

allows_everyone(statement) if "*" in as_list(statement.Principal.AWS)

deny contains sprintf("%s: GitHub must be trusted for one environment only, with StringEquals.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	statement.Principal.Federated
	not trusts_one_environment(statement)
}

trusts_one_environment(statement) if {
	statement.Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
	subject := statement.Condition.StringEquals["token.actions.githubusercontent.com:sub"]
	regex.match(`^repo:[^:*]+:environment:[A-Za-z0-9-]+$`, subject)
}

# These give rights in a form that the rules above cannot read.
unreadable_types := {
	"aws_iam_access_key",
	"aws_iam_group_policy_attachment",
	"aws_iam_policy_attachment",
	"aws_iam_role_policy_attachment",
	"aws_iam_role_policy_attachments_exclusive",
	"aws_iam_user",
	"aws_iam_user_policy_attachment",
}

deny contains sprintf("%s: write the rights out in a policy of a role.", [change.address]) if {
	some change in changes
	change.type in unreadable_types
}

deny contains sprintf("%s: write the rights out in a policy of a role.", [change.address]) if {
	some change in changes
	change.type == "aws_iam_role"
	some attribute in ["managed_policy_arns", "inline_policy"]
	count(change.change.after[attribute]) > 0
}

unchecked contains sprintf("%s: %s is not known yet.", [change.address, attribute]) if {
	some change in changes
	some attribute in policy_attributes
	change.change.after_unknown[attribute] == true
}

policy_attributes := {"policy", "assume_role_policy"}

policies contains {"address": change.address, "allowed": allowed} if {
	some change in changes
	some attribute in policy_attributes
	document := json.unmarshal(change.change.after[attribute])
	allowed := [statement | some statement in as_list(document.Statement); statement.Effect == "Allow"]
}
