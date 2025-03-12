#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

getHubStackOutputs() {
    echo "Retrieving Hub Stack outputs..."
    
    VPC_ENDPOINT_SERVICE_NAME=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "${HUB_PROFILE}" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointServiceName'].OutputValue" \
        --output text)
    
    HUB_ACCOUNT_ID=$(aws sts get-caller-identity \
        --profile "${HUB_PROFILE}" \
        --query "Account" \
        --output text)
    
    USER_POOL_CLIENT_ID=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "${HUB_PROFILE}" \
        --query "Stacks[0].Outputs[?OutputKey=='UserPoolClientId'].OutputValue" \
        --output text)

    VPC_ENDPOINT_SERVICE_AZS=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointServiceAZs'].OutputValue | [0]" \
        --output text)


    echo "VPC Endpoint Service Name: $VPC_ENDPOINT_SERVICE_NAME"
    echo "VPC Endpoint Service AZs: $VPC_ENDPOINT_SERVICE_AZS"
    echo "Hub Account ID: $HUB_ACCOUNT_ID"
    echo "User Pool Client ID: $USER_POOL_CLIENT_ID"
    echo ""
}

deployTenantStack() {
    
    aws cloudformation create-stack \
        --stack-name "$SPOKE_STACK_NAME" \
        --template-body file://../cloudformation/tenantResources.yaml \
        --parameters "[
            {
                \"ParameterKey\": \"VPCEndpointServiceId\",
                \"ParameterValue\": \"$VPC_ENDPOINT_SERVICE_NAME\"
            },
            {
                \"ParameterKey\": \"HubAccountId\",
                \"ParameterValue\": \"$HUB_ACCOUNT_ID\"
            },
            {
                \"ParameterKey\": \"SupportedAZs\",
                \"ParameterValue\": \"$VPC_ENDPOINT_SERVICE_AZS\"
            }
        ]" \
        --profile "$SPOKE_PROFILE" \
        --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM


    echo "Waiting for stack creation to complete..."
    aws cloudformation wait stack-create-complete --stack-name "$SPOKE_STACK_NAME" --profile "$SPOKE_PROFILE"

    return $?
}

getTenantStackOutputs() {
    
    SSMSessionManagerURL=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE_STACK_NAME" \
        --query "Stacks[0].Outputs[?OutputKey=='SSMSessionManagerURL'].OutputValue" \
        --profile "$SPOKE_PROFILE" \
        --output text)
    
    VPCEndpointId=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE_STACK_NAME" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointId'].OutputValue" \
        --profile "$SPOKE_PROFILE" \
        --output text)
    
    AppEndpoint=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE_STACK_NAME" \
        --query "Stacks[0].Outputs[?OutputKey=='AppEndpoint'].OutputValue" \
        --profile "$SPOKE_PROFILE" \
        --output text)

    echo "SSM Session Manager URL: $SSMSessionManagerURL"
    echo "App Endpoint: $AppEndpoint"
    echo "VPC Endpoint ID: $VPCEndpointId"
    echo ""
}

echo "Deploying resources for the spoke stack"
echo ""
# Get Hub Stack outputs
getHubStackOutputs
if deployTenantStack; then
    echo "Completed deploying resources for the spoke Stack"
    getTenantStackOutputs
else
    echo "Failed to create the spoke stack."
    return 1
fi