package workflows_test

import data.workflows

pinned := "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"

workflow(job) := {"permissions": {"contents": "read"}, "jobs": {"example": job}}

environment := "${{ inputs.cloud }}-${{ inputs.environment }}"

plan_job := {
	"environment": sprintf("%s-plan", [environment]),
	"steps": [{"run": "scripts/check-approval.sh \"$CLOUD-$ENVIRONMENT\""}],
}

apply_job := {
	"needs": "plan",
	"environment": environment,
	"permissions": {"contents": "read", "id-token": "write"},
	"steps": [{"uses": pinned}, {"run": "terraform apply -input=false change.tfplan"}],
}

names := {"CLOUD": "${{ inputs.cloud }}", "ENVIRONMENT": "${{ inputs.environment }}"}

apply_workflow(plan, apply) := {"permissions": {}, "env": names, "jobs": {"plan": plan, "apply": apply}}

test_allows_applying_an_approved_plan if {
	count(workflows.deny) == 0 with input as apply_workflow(plan_job, apply_job)
}

test_refuses_to_apply_in_any_other_environment if {
	every other in [sprintf("%s-plan", [environment]), "production", {"name": environment}] {
		job := object.union(apply_job, {"environment": other})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
	without := object.remove(apply_job, ["environment", "permissions"])
	count(workflows.deny) == 1 with input as apply_workflow(plan_job, without)
}

test_refuses_to_apply_without_the_approval_check if {
	count(workflows.deny) == 1 with input as apply_workflow(plan_job, object.remove(apply_job, ["needs"]))
	unchecked := object.union(plan_job, {"steps": [{"run": "terraform plan"}]})
	count(workflows.deny) == 1 with input as apply_workflow(unchecked, apply_job)
}

test_refuses_an_approval_check_that_cannot_stop_the_apply if {
	check := plan_job.steps[0]
	every step in [
		{"run": sprintf("%s || true", [check.run])},
		{"run": "scripts/check-approval.sh aws-dev"},
		object.union(check, {"continue-on-error": true}),
		object.union(check, {"if": "false"}),
		object.union(check, {"env": {"CLOUD": "aws"}}),
	] {
		plan := object.union(plan_job, {"steps": [step]})
		count(workflows.deny) == 1 with input as apply_workflow(plan, apply_job)
	}
	every change in [{"continue-on-error": true}, {"env": {"ENVIRONMENT": "dev"}}] {
		count(workflows.deny) == 1 with input as apply_workflow(object.union(plan_job, change), apply_job)
	}
	renamed := object.union(apply_workflow(plan_job, apply_job), {"env": {"CLOUD": "aws"}})
	count(workflows.deny) == 1 with input as renamed
	always := object.union(apply_job, {"if": "always()"})
	count(workflows.deny) == 1 with input as apply_workflow(plan_job, always)
}

test_refuses_anything_else_where_infrastructure_can_change if {
	every step in [
		{"run": "scripts/deploy.sh"},
		{"run": "az group delete --name x"},
		{"run": "aws s3 rm s3://x"},
		{"uses": "example/deploy@3d3c42e5aac5ba805825da76410c181273ba90b1"},
	] {
		job := object.union(apply_job, {"steps": [step]})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
}

test_refuses_to_change_infrastructure_in_any_other_way if {
	every command in [
		"terraform apply -auto-approve",
		"terraform apply",
		"terraform destroy change.tfplan",
		"terraform import aws_s3_bucket.this name",
		"terraform state rm module.site",
		"terraform force-unlock 1",
		"terraform \\\n  apply",
		"terraform \"apply\"",
		"tofu apply change.tfplan",
		"terraform apply change.tfplan && terraform apply",
	] {
		job := object.union(apply_job, {"steps": [{"run": command}]})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
}

test_refuses_cloud_credentials_without_an_environment if {
	job := {"permissions": {"id-token": "write"}, "steps": []}
	count(workflows.deny) == 1 with input as workflow(job)
}

test_refuses_cloud_credentials_for_the_whole_workflow if {
	every permissions in [{"id-token": "write"}, "write-all"] {
		count(workflows.deny) == 1 with input as {"permissions": permissions, "jobs": {}}
	}
}

test_refuses_a_workflow_that_does_not_limit_its_token if {
	count(workflows.deny) == 1 with input as {"jobs": {}}
}

test_refuses_long_lived_keys if {
	every step in [
		{"uses": pinned, "with": {"aws-access-key-id": "x"}},
		{"run": "true", "env": {"AWS_SECRET_ACCESS_KEY": "x"}},
		{"run": "true", "env": {"ARM_CLIENT_SECRET": "x"}},
		{"uses": pinned, "with": {"creds": "x"}},
		{"run": "true", "env": {"OTHER": "${{ secrets.KEY }}"}},
		{"run": "echo ${{ secrets['KEY'] }}"},
	] {
		count(workflows.deny) == 1 with input as workflow({"steps": [step]})
	}
}

test_refuses_actions_that_can_change_under_the_same_name if {
	every action in ["actions/checkout@v7", "actions/checkout@main", "actions/checkout"] {
		count(workflows.deny) == 1 with input as workflow({"steps": [{"uses": action}]})
	}
}
