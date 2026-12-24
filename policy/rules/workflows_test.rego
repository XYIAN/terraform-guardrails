package workflows_test

import data.workflows

pinned := "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"

workflow(job) := {"permissions": {"contents": "read"}, "jobs": {"example": job}}

safe_apply := {
	"needs": "plan",
	"environment": "prod",
	"permissions": {"contents": "read", "id-token": "write"},
	"steps": [{"uses": pinned}, {"run": "terraform apply -input=false change.tfplan"}],
}

test_allows_applying_a_reviewed_plan_in_an_environment if {
	count(workflows.deny) == 0 with input as workflow(safe_apply)
}

test_refuses_to_apply_without_an_environment if {
	job := object.remove(safe_apply, ["environment", "permissions"])
	count(workflows.deny) == 1 with input as workflow(job)
}

test_refuses_to_apply_without_a_plan_job if {
	count(workflows.deny) == 1 with input as workflow(object.remove(safe_apply, ["needs"]))
}

test_refuses_to_apply_anything_but_the_saved_plan if {
	every command in ["terraform apply -auto-approve", "terraform apply", "terraform destroy change.tfplan"] {
		job := object.union(safe_apply, {"steps": [{"run": command}]})
		count(workflows.deny) == 1 with input as workflow(job)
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
	] {
		count(workflows.deny) == 1 with input as workflow({"steps": [step]})
	}
}

test_refuses_actions_that_can_change_under_the_same_name if {
	every action in ["actions/checkout@v7", "actions/checkout@main", "actions/checkout"] {
		count(workflows.deny) == 1 with input as workflow({"steps": [{"uses": action}]})
	}
}
