.PHONY: check
check:
	terraform fmt -check -diff
	terraform init -backend=false -input=false
	terraform validate
	terraform test
