#!/bin/bash
# Load the variables from the setenv.sh file
source setenv.sh

HUB_ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${HUB_PROFILE}" \
    --query "Account" \
    --output text)

# Function to check if stack exists
stack_exists() {
    aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" >/dev/null 2>&1
}

# Function to deploy or update the Spoke2 Stack for Tenant2
deployTenant2Stack() {
    echo "Checking if stack $SPOKE2_STACK_NAME exists..."
    
    if stack_exists; then
        echo "Stack exists, attempting update..."
        if ! aws cloudformation update-stack \
            --stack-name "$SPOKE2_STACK_NAME" \
            --template-body file://../cloudformation/tenant2Resources.yaml \
            --parameters \
                ParameterKey=HubAccountId,ParameterValue="$HUB_ACCOUNT_ID" \
            --profile "$SPOKE2_PROFILE" \
            --capabilities CAPABILITY_NAMED_IAM; then
            
            if [[ $? -eq 255 && $(aws cloudformation describe-stacks \
                --stack-name "$SPOKE2_STACK_NAME" \
                --profile "$SPOKE2_PROFILE" \
                --query 'Stacks[0].StackStatus' \
                --output text) != "ROLLBACK_IN_PROGRESS" ]]; then
                echo "No updates to be performed."
                return 0
            else
                echo "Stack update failed"
                return 1
            fi
        fi

        echo "Waiting for stack update to complete..."
        if ! aws cloudformation wait stack-update-complete \
            --stack-name "$SPOKE2_STACK_NAME" \
            --profile "$SPOKE2_PROFILE"; then
            echo "Stack update failed"
            return 1
        fi
        echo "Stack update completed successfully"
        
    else
        echo "Stack does not exist, creating new stack..."
        if ! aws cloudformation create-stack \
            --stack-name "$SPOKE2_STACK_NAME" \
            --template-body file://../cloudformation/tenant2Resources.yaml \
            --parameters \
                ParameterKey=HubAccountId,ParameterValue="$HUB_ACCOUNT_ID" \
            --profile "$SPOKE2_PROFILE" \
            --capabilities CAPABILITY_NAMED_IAM; then
            echo "Stack creation failed"
            return 1
        fi

        echo "Waiting for stack creation to complete..."
        if ! aws cloudformation wait stack-create-complete \
            --stack-name "$SPOKE2_STACK_NAME" \
            --profile "$SPOKE2_PROFILE"; then
            echo "Stack creation failed"
            return 1
        fi
        echo "Stack creation completed successfully"
    fi
}

# Execute the deployment function
if ! deployTenant2Stack; then
    echo "Stack deployment failed"
    exit 1
fi

echo "Stack deployment completed successfully"
