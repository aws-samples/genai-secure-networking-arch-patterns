#!/bin/bash

# Load the variables from the setenv.sh file
source ../setenv.sh

# Deploy the Hub Stack
echo "Deploying optional resources in Hub Stack: $HUB_OPTIONAL_STACK_NAME to account $HUB_ACCOUNT_NUMBER"
hub_optional_stack_id=$(aws --profile $HUB_PROFILE cloudformation update-stack \
    --stack-name "$HUB_OPTIONAL_STACK_NAME" \
    --template-body file://hubResources_tenant2.yaml \
    --parameters \
        ParameterKey=Spoke2Account,ParameterValue="$SPOKE2_ACCOUNT_NUMBER" \
    --capabilities CAPABILITY_NAMED_IAM \
    --query 'StackId' \
    --output text)

echo "Waiting for optional resources in the Hub Stack to be created..."
aws cloudformation wait stack-create-complete --stack-name "$hub_optional_stack_id" --profile "$HUB_PROFILE"
exit_status=$?
if [ $exit_status -ne 0 ]; then
    echo "Error: Failed to create stack $hub_optional_stack_id"
    exit $exit_status
else
    echo "Optional resources in Hub Stack deployment completed."
fi
