#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

## Delete the Spoke Stack
echo "Deleting the Spoke Stack: $SPOKE_STACK_NAME"
aws cloudformation delete-stack \
    --stack-name "$SPOKE_STACK_NAME" \
    --profile "$SPOKE_PROFILE"

# Wait for the Spoke Stack deletion to complete
echo "Waiting for the Spoke Stack to be deleted..."
aws cloudformation wait stack-delete-complete \
    --stack-name "$SPOKE_STACK_NAME" \
    --profile "$SPOKE_PROFILE"
echo "Spoke Stack deletion completed."

## Delete the Hub Stack
echo "Deleting the Hub Stack: $HUB_STACK_NAME"
aws cloudformation delete-stack \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE"

# Wait for the Hub Stack deletion to complete
echo "Waiting for the Hub Stack to be deleted..."
aws cloudformation wait stack-delete-complete \
    --stack-name "$HUB_STACK_NAME" \
    --profile "$HUB_PROFILE"
echo "Hub Stack deletion completed."


# Cleanup and delete the bucket
echo "Cleaning up and deleting the lambda layer bucket"
HUB_STACK_NAME_LOWER=${HUB_STACK_NAME,,}
export ARTIFACT_BUCKET_NAME=${HUB_STACK_NAME_LOWER}-lambda-layer
# List all objects in the bucket
aws --profile "$HUB_PROFILE" s3 ls "s3://$ARTIFACT_BUCKET_NAME" --recursive --human-readable --summarize
# Delete all objects in the bucket
aws --profile "$HUB_PROFILE" s3 rm "s3://$ARTIFACT_BUCKET_NAME" --recursive
# Delete the bucket
aws --profile "$HUB_PROFILE" s3 rb "s3://$ARTIFACT_BUCKET_NAME" --force

echo "Cleanup and deletion of lambda layer bucket completed"