#!/bin/bash

# Source the environment variables
source ../setenv.sh

SPOKE2_ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${SPOKE2_PROFILE}" \
    --query "Account" \
    --output text)

get_resource_share_arn() {
    #echo "Getting Resource Share ARN from hub stack..."
    aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='ResourceShareArn'].OutputValue" \
        --output text
}

create_ram_share() {
    local resource_share_arn=$1
    aws --profile "$HUB_PROFILE" ram associate-resource-share \
        --resource-share-arn "$RESOURCE_SHARE_ARN" \
        --principals "$SPOKE2_ACCOUNT_ID"
}

get_invitation_arn() {
    local resource_share_arn=$1
    #echo "Getting invitation ARN for resource share..."
    aws ram get-resource-share-invitations \
        --profile "$SPOKE2_PROFILE" \
        --query "resourceShareInvitations[?resourceShareArn=='${resource_share_arn}'].resourceShareInvitationArn" \
        --output text
}

accept_ram_share() {
    local invitation_arn=$1
    #echo "Accepting RAM share invitation..."
    aws ram accept-resource-share-invitation \
        --resource-share-invitation-arn "$invitation_arn" \
        --profile "$SPOKE2_PROFILE"
}

wait_for_ram_acceptance() {
    local invitation_arn=$1
    echo "Waiting for RAM share acceptance to complete..."
    while true; do
        STATUS=$(aws ram get-resource-share-invitations \
            --profile "$SPOKE2_PROFILE" \
            --query "resourceShareInvitations[?resourceShareInvitationArn=='${invitation_arn}'].status" \
            --output text)
        
        echo "Current status: $STATUS"
        
        if [ "$STATUS" = "ACCEPTED" ]; then
            echo "RAM share has been successfully accepted"
            return 0
        elif [ "$STATUS" = "FAILED" ]; then
            echo "RAM share acceptance failed"
            return 1
        fi
        
        echo "Waiting 30 seconds before checking again..."
        sleep 30
    done
}

get_spoke_stack_outputs() {
    echo "Getting spoke stack outputs..."
    VPC_ID=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='VpcId'].OutputValue" \
        --output text)

    SUBNET_1_ID=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='PrivateSubnet1Id'].OutputValue" \
        --output text)

    SUBNET_2_ID=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='PrivateSubnet2Id'].OutputValue" \
        --output text)

    SECURITY_GROUP_ID=$(aws cloudformation describe-stacks \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointSecurityGroupId'].OutputValue" \
        --output text)
}

get_resource_config_arn() {
#    echo "Getting shared resource configuration ARN..."
    aws vpc-lattice list-resource-configurations \
        --max-results 100 \
        --profile "$SPOKE2_PROFILE" \
        --query "items[?name=='llmproxy-alb-config'].arn" \
        --output text
}

create_resource_endpoint() {
    #echo "nikhil-create_resource_endpoint"
    local resource_config_arn=$1


    aws ec2 create-vpc-endpoint \
        --vpc-id "$VPC_ID" \
        --tag-specifications "[{\"ResourceType\":\"vpc-endpoint\",\"Tags\":[{\"Key\":\"Name\",\"Value\":\"spoke-resource-vpc-endpoint\"}]}]" \
        --vpc-endpoint-type "Resource" \
        --resource-configuration-arn "$resource_config_arn" \
        --subnet-ids "$SUBNET_1_ID" "$SUBNET_2_ID" \
        --security-group-ids "$SECURITY_GROUP_ID" \
        --ip-address-type "ipv4" \
        --profile "$SPOKE2_PROFILE" \
        --query "VpcEndpoint.VpcEndpointId" \
        --output text
}


wait_for_endpoint_creation() {
    local endpoint_id=$1
    echo "Waiting for VPC endpoint creation to complete..."
    while true; do
        STATUS=$(aws ec2 describe-vpc-endpoints \
            --vpc-endpoint-ids "$endpoint_id" \
            --profile "$SPOKE2_PROFILE" \
            --query "VpcEndpoints[0].State" \
            --output text)
        
        echo "Endpoint status: $STATUS"
        
        if [ "$STATUS" = "Available" ]; then    # Changed from "available" to "Available"
            echo "VPC endpoint is now active"
            return 0
        elif [ "$STATUS" = "Failed" ]; then     # Changed from "failed" to "Failed"
            echo "VPC endpoint creation failed"
            return 1
        fi
        
        echo "Waiting 30 seconds before checking again..."
        sleep 30
    done
}

get_endpoint_dns_name() {
    local endpoint_id=$1
    echo "Getting DNS name for VPC endpoint $endpoint_id..."
    
    # Print command for debugging
    echo "Command to execute:"
    echo aws ec2 describe-vpc-endpoint-associations \
        --vpc-endpoint-ids "$endpoint_id" \
        --profile "$SPOKE2_PROFILE"

    # Get the DNS name
    DNS_NAME=$(aws ec2 describe-vpc-endpoint-associations \
        --vpc-endpoint-ids "$endpoint_id" \
        --profile "$SPOKE2_PROFILE" \
        --query "VpcEndpointAssociations[0].DnsEntry.DnsName" \
        --output text)

    if [ -z "$DNS_NAME" ]; then
        echo "Error: Could not retrieve DNS name for endpoint $endpoint_id"
        return 1
    fi

    echo "DNS Name: $DNS_NAME"
    echo "$DNS_NAME"
}



main() {
    # Verify environment variables are set
    if [ -z "$SPOKE2_PROFILE" ] || [ -z "$HUB_PROFILE" ] || [ -z "$SPOKE2_STACK_NAME" ] || [ -z "$HUB_STACK_NAME" ]; then
        echo "Error: Required environment variables are not set"
        exit 1
    fi

    # Get and accept RAM share
    RESOURCE_SHARE_ARN=$(get_resource_share_arn)
    if [ -z "$RESOURCE_SHARE_ARN" ]; then
        echo "Error: Could not get Resource Share ARN"
        exit 1
    fi

    create_ram_share "$RESOURCE_SHARE_ARN" || exit 1

    INVITATION_ARN=$(get_invitation_arn "$RESOURCE_SHARE_ARN")
    if [ -z "$INVITATION_ARN" ]; then
        echo "Error: Could not get invitation ARN"
        exit 1
    fi

    echo "Invitation ARN: $INVITATION_ARN"

    accept_ram_share "$INVITATION_ARN"
    wait_for_ram_acceptance "$INVITATION_ARN" || exit 1

    # Get necessary stack outputs
    get_spoke_stack_outputs

    #Get resource configuration ARN and create endpoint
    RESOURCE_CONFIG_ARN=$(get_resource_config_arn)
    if [ -z "$RESOURCE_CONFIG_ARN" ]; then
        echo "Error: Could not find resource configuration"
        exit 1
    fi

    ENDPOINT_ID=$(create_resource_endpoint "$RESOURCE_CONFIG_ARN" | tee /dev/tty)
    echo $ENDPOINT_ID
    if [ -z "$ENDPOINT_ID" ]; then
        echo "Error: Failed to create resource endpoint"
        exit 1
    fi

    wait_for_endpoint_creation "$ENDPOINT_ID" || exit 1

    # Get the DNS name
    DNS_NAME=$(get_endpoint_dns_name "$ENDPOINT_ID")
    if [ -z "$DNS_NAME" ]; then
        echo "Error: Failed to get DNS name for endpoint"
        exit 1
    fi

    echo "VPC endpoint setup completed successfully"
    echo "Endpoint DNS Name: $DNS_NAME"
}

# Execute main function
main
