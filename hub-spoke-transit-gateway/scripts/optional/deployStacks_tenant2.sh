#!/bin/bash

# Load the variables from the setenv.sh file
source ../setenv.sh

# USER_EMAIL="<user email for tenant2>"
# PASSWORD="<password for tenant2>"

read -p "Enter Username for tenant2: " username
read -sp "Enter Password for tenant2: " password
echo # Add newline after password input

USER_EMAIL=$username
PASSWORD=$password
TENANT="tenant2"


# Function to deploy the Spoke2 Stack for Tenant2
deployTenant2Stack() {
    echo "Deploying Spoke Stack for another tenant: $SPOKE2_STACK_NAME to account $SPOKE2_ACCOUNT_NUMBER"
    spoke2_stack_id=$(aws cloudformation create-stack \
        --stack-name "$SPOKE2_STACK_NAME" \
        --template-body file://spokeResources_tenant2.yaml \
        --parameters \
            ParameterKey=HubAccount,ParameterValue="$HUB_ACCOUNT_NUMBER" \
            ParameterKey=BedrockModelId,ParameterValue="$TENANT2_MODEL" \
        --profile "$SPOKE2_PROFILE" \
        --capabilities CAPABILITY_NAMED_IAM \
        --query 'StackId' \
        --output text)

    echo "Waiting for the Spoke2 Stack to be created..."
    aws cloudformation wait stack-create-complete --stack-name "$spoke2_stack_id" --profile "$SPOKE2_PROFILE"
    echo "Spoke2 Stack creation completed."
    echo ""
}

# Function to share the Transit Gateway with another tenant
shareTGWwithTenant2() {
    echo "Sharing the Transit Gateway from Hub account account $HUB_ACCOUNT_NUMBER with tenant 2 account $SPOKE2_ACCOUNT_NUMBER"
    
    #Get the Transit Gateway Resource Share ARN from the Hub stack
    TGW_RAM_SHARE_ARN=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWResourceShareArn`].OutputValue' --output text)

    #Create a new RAM association in the hub account
    aws --profile $HUB_PROFILE ram associate-resource-share --resource-share-arn $TGW_RAM_SHARE_ARN --principals $SPOKE2_ACCOUNT_NUMBER

    # Get the TGW resource share ARN from the hub account
    TGW_RAM_SHARE=$(aws --profile $SPOKE2_PROFILE ram get-resource-share-invitations --query 'resourceShareInvitations[*].resourceShareInvitationArn' --output text)
    echo "Accepting Transit Gateway RAM share : $TGW_RAM_SHARE"

    # Accept the TGW resource share invitation
    aws --profile $SPOKE2_PROFILE ram accept-resource-share-invitation --resource-share-invitation-arn $TGW_RAM_SHARE > /dev/null

    # Wait for the share to be accepted
    share_status="PENDING"
    while [ "$share_status" != "ACCEPTED" ]; do
        share_status=$(aws --profile $SPOKE2_PROFILE ram get-resource-share-invitations --resource-share-invitation-arns $TGW_RAM_SHARE --query 'resourceShareInvitations[*].status' --output text)
        echo "Transit Gateway share acceptance status: $share_status"
        sleep 30
    done

    echo "Completed associating Transit Gateway resource share between Hub account account $HUB_ACCOUNT_NUMBER and tenant 2 account $SPOKE2_ACCOUNT_NUMBER"
    echo ""
}    

# Function to update routes between provider VPC in hub account and Spoke2 VPC
updateRoutesforTenant2(){
    echo "Updating route tables in $SPOKE2_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
    
    TGWID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

    # Get the stack output values from the spoke stack
    SPOKE_PRIVATE_ROUTE_TABLE_1=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokePrivateRouteTable1`].OutputValue' --output text)
    SPOKE_PRIVATE_ROUTE_TABLE_2=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokePrivateRouteTable2`].OutputValue' --output text)

    # Add routes to the spoke private route tables
    aws --profile $SPOKE2_PROFILE ec2 create-route --route-table-id $SPOKE_PRIVATE_ROUTE_TABLE_1 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID
    aws --profile $SPOKE2_PROFILE ec2 create-route --route-table-id $SPOKE_PRIVATE_ROUTE_TABLE_2 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID

    echo "Completed Updating route tables in $SPOKE2_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
    echo ""
}

# Function to create a Transit Gateway attachment for tenant2 in the Spoke2 VPC
createTGWAttachmentforTenant2() {
    echo "Creating Transit Gateway Attachment in Spoke2 VPC"
    # Get the stack output values from the spoke stack
    SUBNET_ID_1=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SubnetID1`].OutputValue' --output text)
    SUBNET_ID_2=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SubnetID2`].OutputValue' --output text)
    VPC_ID=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokeVPCID`].OutputValue' --output text)

    # Get the transit gateway ID from the hub stack
    TRANSIT_GATEWAY_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

    # Create the transit gateway attachment
    echo "Creating Transit Gateway Attachment..."
    TRANSIT_GATEWAY_ATTACHMENT_ID=$(aws --profile $SPOKE2_PROFILE ec2 create-transit-gateway-vpc-attachment --transit-gateway-id $TRANSIT_GATEWAY_ID --vpc-id $VPC_ID --subnet-ids $SUBNET_ID_1 $SUBNET_ID_2 --query 'TransitGatewayVpcAttachment.TransitGatewayAttachmentId' --output text)

    # Wait for the attachment to be available
    ATTACHMENT_STATE="pending"
    while [ "$ATTACHMENT_STATE" != "available" ]; do
        ATTACHMENT_STATE=$(aws --profile $SPOKE2_PROFILE ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids $TRANSIT_GATEWAY_ATTACHMENT_ID --query 'TransitGatewayVpcAttachments[0].State' --output text)
        echo "Transit Gateway Attachment State: $ATTACHMENT_STATE"
        sleep 30
    done

    echo "Completed creating Transit Gateway Attachment in Spoke2 VPC"
    echo ""
}

# Function to add a tenant mapping for tenant2 in the Spoke2 VPC
addTenantMappingforTenant2() {
    echo "Adding Tenant Mapping for Tenant2"

    # Get the DynamoDB table name
    DYNAMODB_MAPPING_TABLE=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`MappingDynamoDBTable`].OutputValue' --output text)
    echo "Inserting mapping record into DynamoDB table : $DYNAMODB_MAPPING_TABLE"

    # Get assume role from spoke stack
    BEDROCK_ASSUME_ROLE=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`BedrockHubAssumeRole`].OutputValue' --output text)

    # Get Bedrock runtime VPC endpoint DNS
    BEDROCK_VPCE_DNS=$(aws --profile $SPOKE2_PROFILE cloudformation describe-stacks --stack-name $SPOKE2_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`BedrockRuntimeVPCEDNS`].OutputValue' --output text)

    #Update the mapping table for tenant1.
    db_insert_response=$(aws --profile $HUB_PROFILE dynamodb put-item --table-name "$DYNAMODB_MAPPING_TABLE" --item '{"tenant_id": {"S": "tenant2"}, "cross_account_role_arn": {"S": "'"$BEDROCK_ASSUME_ROLE"'"}, "llm_uri": {"S": "tenant2/invoke"}, "tenant_bedrock_vpce_dns": {"S": "'"$BEDROCK_VPCE_DNS"'"}, "model_id": {"S": "'"$TENANT2_MODEL"'"}}' --return-consumed-capacity TOTAL)
    
    # Retrieve the mapping record
    db_get_response=$(aws --profile $HUB_PROFILE dynamodb get-item --table-name "$DYNAMODB_MAPPING_TABLE" --key '{"tenant_id": {"S": "tenant2"}}' --return-consumed-capacity TOTAL)

    echo "Inserted mapping: $db_get_response"
    echo ""
}

# Function to create a Cognito user for tenant2
createCognitoUserforTenant2() {
    # Get Cognito userpool id from Hub Stack
    USERPOOL_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`CognitoUserPoolId`].OutputValue' --output text)

    echo "Creating user $USER_EMAIL"
    aws --profile $HUB_PROFILE cognito-idp admin-create-user --user-pool-id $USERPOOL_ID --username $USER_EMAIL --user-attributes "Name='email',Value=${USER_EMAIL}" "Name='custom:tenant_id',Value=${TENANT}" "Name='email_verified',Value='true'" > /dev/null

    echo "Setting password for user $USER_EMAIL"
    aws --profile $HUB_PROFILE cognito-idp admin-set-user-password --user-pool-id $USERPOOL_ID --username $USER_EMAIL --password $PASSWORD --permanent

    echo "Completed creating user $USER_EMAIL in userpool $USERPOOL_ID"
    echo ""
}

# Function to deploy the Spoke2 Stack for Tenant2
deployHubResourcesForTenant2() {
    # Deploy the Hub Stack
    echo "Deploying optional resources in Hub Stack: $HUB_OPTIONAL_STACK_NAME to account $HUB_ACCOUNT_NUMBER"
    hub_optional_stack_id=$(aws --profile $HUB_PROFILE cloudformation create-stack \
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
    echo ""
}

echo "Deploying resources in the common hub account and a dedicated stack account for Tenant2"
echo ""
deployTenant2Stack
shareTGWwithTenant2
createTGWAttachmentforTenant2
updateRoutesforTenant2
addTenantMappingforTenant2
createCognitoUserforTenant2
deployHubResourcesForTenant2
echo "Completed deploying resources for Tenant2"