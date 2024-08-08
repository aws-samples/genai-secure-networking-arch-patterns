#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Setup Lambda layer
echo "Copying lambda layer package to a S3 bucket"
HUB_STACK_NAME_LOWER=${HUB_STACK_NAME,,}
export ARTIFACT_BUCKET_NAME=${HUB_STACK_NAME_LOWER}-lambda-layer
# aws --profile "$HUB_PROFILE" s3 mb "s3://$ARTIFACT_BUCKET_NAME" --profile "$HUB_PROFILE"
# aws --profile "$HUB_PROFILE" s3 cp ../layer/jwt_lambda_layer.zip s3://${ARTIFACT_BUCKET_NAME}/layer/
# echo "Copied lambda layer package to s3://${ARTIFACT_BUCKET_NAME}/layer"


# Deploy the Hub Stack
echo "Deploying Hub Stack: $HUB_STACK_NAME to account $HUB_ACCOUNT_NUMBER"
hub_stack_id=$(aws cloudformation update-stack \
    --stack-name "$HUB_STACK_NAME" \
    --template-body file://../hubResources.yaml \
    --parameters \
        ParameterKey=SpokeAccount,ParameterValue="$SPOKE_ACCOUNT_NUMBER" \
        ParameterKey=KeyPairName,ParameterValue="$KEY_PAIR_NAME" \
        ParameterKey=LambdaLayerBucket,ParameterValue=${ARTIFACT_BUCKET_NAME} \
    --profile "$HUB_PROFILE" \
    --capabilities CAPABILITY_NAMED_IAM \
    --query 'StackId' \
    --output text)

echo "Waiting for the Hub Stack to be created..."
aws cloudformation wait stack-create-complete --stack-name "$hub_stack_id" --profile "$HUB_PROFILE"
echo "Hub Stack creation completed."
