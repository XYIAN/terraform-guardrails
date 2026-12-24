package terraform_test

import data.terraform

resource(type, change) := {
	"address": sprintf("%s.this", [type]),
	"module_address": "module.example",
	"type": type,
	"change": object.union({"actions": ["create"], "after": {}, "after_unknown": {}}, change),
}

plan(resources) := {"resource_changes": resources}

test_refuses_to_delete_or_replace_anything if {
	every actions in [["delete"], ["delete", "create"], ["create", "delete"]] {
		change := resource("aws_cloudfront_distribution", {"actions": actions, "after": null})
		count(terraform.deny) == 1 with input as plan([change])
	}
}

test_allows_creating_and_updating if {
	every actions in [["create"], ["update"], ["no-op"], ["read"]] {
		count(terraform.deny) == 0 with input as plan([resource("aws_cloudfront_distribution", {"actions": actions})])
	}
}
