#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

createLambdaLayerBucket() {
    echo "Building and uploading lambda layer package to S3 bucket"
    HUB_STACK_NAME_LOWER=${HUB_STACK_NAME,,}
    export ARTIFACT_BUCKET_NAME="${HUB_STACK_NAME_LOWER}-${HUB_ACCOUNT_NUMBER}-lambda-layer"
    aws --profile "$HUB_PROFILE" s3 mb "s3://$ARTIFACT_BUCKET_NAME" --profile "$HUB_PROFILE"
    
    # Build the lambda layer
    cd ../layer
    #rm -rf python jwt_lambda_layer.zip
    mkdir -p python
    pip install -r requirements.txt -t python/
    zip -r jwt_lambda_layer.zip python/
    
    # Upload to S3
    aws --profile "$HUB_PROFILE" s3 cp jwt_lambda_layer.zip s3://${ARTIFACT_BUCKET_NAME}/layer/
    
    # Clean up
    rm -rf python jwt_lambda_layer.zip
    cd ../scripts
    
    echo "Built and uploaded lambda layer package to s3://${ARTIFACT_BUCKET_NAME}/layer"
    echo ""
}


# Deploy the Hub Stack
deployHubStack(){
    echo "Deploying Hub Stack: $HUB_STACK_NAME to account $HUB_ACCOUNT_NUMBER"
    HUB_STACK_NAME_LOWER=${HUB_STACK_NAME,,}
    export ARTIFACT_BUCKET_NAME="${HUB_STACK_NAME_LOWER}-${HUB_ACCOUNT_NUMBER}-lambda-layer"
    hub_stack_id=$(aws cloudformation create-stack \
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
    echo ""
}

# Deploy the Spoke Stack
deployTenant1Stack(){
    echo "Deploying Spoke Stack: $SPOKE_STACK_NAME to account $SPOKE_ACCOUNT_NUMBER"
    spoke_stack_id=$(aws cloudformation create-stack \
        --stack-name "$SPOKE_STACK_NAME" \
        --template-body file://../spokeResources.yaml \
        --parameters \
            ParameterKey=HubAccount,ParameterValue="$HUB_ACCOUNT_NUMBER" \
            ParameterKey=BedrockModelId,ParameterValue="$TENANT1_MODEL" \
        --profile "$SPOKE_PROFILE" \
        --capabilities CAPABILITY_NAMED_IAM \
        --query 'StackId' \
        --output text)

    echo "Waiting for the Spoke Stack to be created..."
    aws cloudformation wait stack-create-complete --stack-name "$spoke_stack_id" --profile "$SPOKE_PROFILE"
    echo "Spoke Stack creation completed."
    echo ""
}

echo "Deploying Hub and Spoke Stacks"
echo ""
createLambdaLayerBucket
deployHubStack
deployTenant1Stack
echo "Completed deploying Hub and Spoke Stacks"