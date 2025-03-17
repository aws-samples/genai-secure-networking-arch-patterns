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

checkStackExists() {
    aws cloudformation describe-stacks \
        --stack-name "$SPOKE_STACK_NAME" \
        --profile "$SPOKE_PROFILE" >/dev/null 2>&1
    return $?
}

deployTenantStack() {
    local stack_action
    local wait_condition
    
    if checkStackExists; then
        echo "Stack already exists. Updating stack..."
        stack_action="update-stack"
        wait_condition="stack-update-complete"
    else
        echo "Creating new stack..."
        stack_action="create-stack"
        wait_condition="stack-create-complete"
    fi

    aws cloudformation $stack_action \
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

    if [ $? -eq 0 ]; then
        echo "Waiting for stack $wait_condition..."
        aws cloudformation wait $wait_condition \
            --stack-name "$SPOKE_STACK_NAME" \
            --profile "$SPOKE_PROFILE"
        return $?
    else
        return 1
    fi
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
    echo "Failed to create/update the spoke stack."
    exit 1
fi