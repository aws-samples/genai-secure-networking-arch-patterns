#!/bin/bash
# Load the variables from the setenv.sh file
source ../setenv.sh

HUB_ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${HUB_PROFILE}" \
    --query "Account" \
    --output text)

SPOKE2_ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${SPOKE2_PROFILE}" \
    --query "Account" \
    --output text)


# Function to check if stack exists
stack_exists() {
    aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" >/dev/null 2>&1
}

shareResourceWithTenant2() {
    echo "Sharing resources from Hub account $HUB_ACCOUNT_ID with Tenant 2 account $SPOKE2_ACCOUNT_ID"
    
    # Get the Resource Share ARN from the Hub stack
    RESOURCE_SHARE_ARN=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='ResourceShareArn'].OutputValue" \
        --output text)
    echo "Resource Share ARN: $RESOURCE_SHARE_ARN"

    # Create a new RAM association in the hub account
    echo "Creating RAM association..."
    aws --profile "$HUB_PROFILE" ram associate-resource-share \
        --resource-share-arn "$RESOURCE_SHARE_ARN" \
        --principals "$SPOKE2_ACCOUNT_ID"

    echo "Waiting for resource share invitation..."
    sleep 10  # Brief pause to allow invitation to propagate

    # Get the resource share invitation in the spoke2 account
    RESOURCE_SHARE_INVITATION=$(aws --profile "$SPOKE2_PROFILE" ram get-resource-share-invitations \
        --query 'resourceShareInvitations[*].resourceShareInvitationArn' \
        --output text)
    echo "Resource Share Invitation ARN: $RESOURCE_SHARE_INVITATION"

    # Accept the resource share invitation
    echo "Accepting resource share invitation..."
    aws --profile "$SPOKE2_PROFILE" ram accept-resource-share-invitation \
        --resource-share-invitation-arn "$RESOURCE_SHARE_INVITATION"

    # Wait for the share to be accepted
    echo "Waiting for resource share acceptance..."
    share_status="PENDING"
    while [ "$share_status" != "ACCEPTED" ]; do
        share_status=$(aws --profile "$SPOKE2_PROFILE" ram get-resource-share-invitations \
            --resource-share-invitation-arns "$RESOURCE_SHARE_INVITATION" \
            --query 'resourceShareInvitations[*].status' \
            --output text)
        echo "Resource share acceptance status: $share_status"
        sleep 30
    done

    echo "Successfully shared resources between Hub account $HUB_ACCOUNT_NUMBER and Tenant 2 account $SPOKE2_ACCOUNT_NUMBER"
    echo ""
}



# Function to deploy or update the Spoke2 Stack for Tenant2
deployTenant2Stack() {
    echo "Checking if stack $SPOKE2_STACK_NAME exists..."
    
    if stack_exists; then
        echo "Stack exists, attempting update..."
        if ! aws cloudformation update-stack \
            --stack-name "$SPOKE2_STACK_NAME" \
            --template-body file://../../cloudformation/tenant2Resources.yaml \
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
            --template-body file://../../cloudformation/tenant2Resources.yaml \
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

get_resource_config_arn() {
#    echo "Getting shared resource configuration ARN..."
    aws vpc-lattice list-resource-configurations \
        --max-results 100 \
        --profile "$SPOKE2_PROFILE" \
        --query "items[?name=='llmproxy-alb-config'].arn" \
        --output text
}

# Execute the deployment function
if ! deployTenant2Stack; then
    echo "Stack deployment failed"
    exit 1
fi
echo "Stack deployment completed successfully"
