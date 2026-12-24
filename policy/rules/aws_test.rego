package terraform_test

import data.terraform

policy(statement) := json.marshal({"Version": "2012-10-17", "Statement": [statement]})

closed := {
	"block_public_acls": true,
	"block_public_policy": true,
	"ignore_public_acls": true,
	"restrict_public_buckets": true,
}

bucket := resource("aws_s3_bucket", {})

trust(condition) := resource("aws_iam_role", {"after": {"assume_role_policy": policy({
	"Effect": "Allow",
	"Principal": {"Federated": "arn"},
	"Action": "sts:AssumeRoleWithWebIdentity",
	"Condition": condition,
})}})

test_refuses_a_bucket_without_a_public_access_block if {
	count(terraform.deny) == 1 with input as plan([bucket])
}

test_refuses_a_block_that_is_partly_open if {
	every setting in object.keys(closed) {
		block := resource("aws_s3_bucket_public_access_block", {"after": object.union(closed, {setting: false})})
		count(terraform.deny) == 1 with input as plan([bucket, block])
	}
}

test_refuses_a_block_that_belongs_to_another_module if {
	block := object.union(
		resource("aws_s3_bucket_public_access_block", {"after": closed}),
		{"module_address": "module.other"},
	)
	count(terraform.deny) == 1 with input as plan([bucket, block])
}

test_allows_a_closed_bucket if {
	block := resource("aws_s3_bucket_public_access_block", {"after": closed})
	count(terraform.deny) == 0 with input as plan([bucket, block])
}

test_refuses_policies_that_allow_too_much if {
	every statement in [
		{"Effect": "Allow", "Action": "*", "Resource": "arn"},
		{"Effect": "Allow", "Action": ["s3:GetObject", "iam:*"], "Resource": "arn"},
		{"Effect": "Allow", "Action": "*:*", "Resource": "arn"},
		{"Effect": "Allow", "Action": "IAM:*", "Resource": "arn"},
		{"Effect": "Allow", "Action": "iam:?*", "Resource": "arn"},
		{"Effect": "Allow", "Action": "i*:PassRole", "Resource": "arn"},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "NotPrincipal": {"AWS": "arn"}},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": "*"},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": {"AWS": "*"}},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": {"AWS": ["arn", "*"]}},
		{"Effect": "Allow", "NotAction": "s3:GetObject", "Resource": "arn"},
	] {
		role_policy := resource("aws_iam_role_policy", {"after": {"policy": policy(statement)}})
		count(terraform.deny) == 1 with input as plan([role_policy])
	}
}

test_allows_policies_that_name_their_actions if {
	every statement in [
		{"Effect": "Allow", "Action": ["s3:GetObject", "s3:GetBucket*"], "Resource": "arn"},
		{"Effect": "Deny", "Action": "s3:*", "Resource": "arn", "Principal": "*"},
	] {
		role_policy := resource("aws_iam_role_policy", {"after": {"policy": policy(statement)}})
		count(terraform.deny) == 0 with input as plan([role_policy])
	}
}

test_allows_trust_in_one_github_environment if {
	count(terraform.deny) == 0 with input as plan([trust(one_environment)])
}

one_environment := {"StringEquals": {
	"token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
	"token.actions.githubusercontent.com:sub": "repo:o@1/r@2:environment:prod",
}}

test_refuses_trust_in_github_whatever_the_action_is_called if {
	every action in ["sts:AssumeRole*", "STS:AssumeRoleWithWebIdentity"] {
		statement := {"Effect": "Allow", "Principal": {"Federated": "arn"}, "Action": action}
		role := resource("aws_iam_role", {"after": {"assume_role_policy": policy(statement)}})
		count(terraform.deny) == 1 with input as plan([role])
	}
}

test_refuses_rights_that_the_policies_cannot_read if {
	every type in ["aws_iam_role_policy_attachment", "aws_iam_policy_attachment", "aws_iam_access_key", "aws_iam_user"] {
		count(terraform.deny) == 1 with input as plan([resource(type, {})])
	}
	every attributes in [{"managed_policy_arns": ["arn"]}, {"inline_policy": [{"name": "x"}]}] {
		count(terraform.deny) == 1 with input as plan([resource("aws_iam_role", {"after": attributes})])
	}
}

test_refuses_wider_trust_in_github if {
	every condition in [
		{},
		{"StringEquals": {"token.actions.githubusercontent.com:aud": "sts.amazonaws.com"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o/r:environment:prod"}},
		{"StringLike": {"token.actions.githubusercontent.com:sub": "repo:o/r:environment:prod"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o/r:ref:refs/heads/main"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o/r:*"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": ["repo:o/r:environment:prod", "repo:o/r:pull_request"]}},
	] {
		count(terraform.deny) == 1 with input as plan([trust(condition)])
	}
}

test_reports_a_policy_that_is_not_known_yet if {
	unknown := resource("aws_s3_bucket_policy", {"after": {}, "after_unknown": {"policy": true}})
	count(terraform.unchecked) == 1 with input as plan([unknown])
	count(terraform.deny) == 0 with input as plan([unknown])
}
