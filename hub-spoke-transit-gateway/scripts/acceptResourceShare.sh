#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the TGW resource share ARN from the hub account
TGW_RAM_SHARE=$(aws --profile $SPOKE_PROFILE ram get-resource-share-invitations --query 'resourceShareInvitations[*].resourceShareInvitationArn' --output text)
echo "Accepting Transit Gateway RAM share : $TGW_RAM_SHARE"

# Accept the TGW resource share invitation
aws --profile $SPOKE_PROFILE ram accept-resource-share-invitation --resource-share-invitation-arn $TGW_RAM_SHARE > /dev/null

# Wait for the share to be accepted
share_status="PENDING"
while [ "$share_status" != "ACCEPTED" ]; do
    share_status=$(aws --profile $SPOKE_PROFILE ram get-resource-share-invitations --resource-share-invitation-arns $TGW_RAM_SHARE --query 'resourceShareInvitations[*].status' --output text)
    echo "Transit Gateway share acceptance status: $share_status"
    sleep 30
done

echo "Transit Gateway share has been accepted."