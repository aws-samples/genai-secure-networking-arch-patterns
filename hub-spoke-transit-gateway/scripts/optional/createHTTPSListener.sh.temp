#!/bin/bash

# Load the variables from the setenv.sh file
source ../setenv.sh

#Specify the SSL certificate ARN for the HTTPS listener in the HUB account
#SSL_CERTIFICATE_ARN="arn:aws:acm:region:account-id:certificate/1234567890ab-cdef-ghij-klmn-opqrstuvwxyz"
SSL_CERTIFICATE_ARN="arn:aws:acm:us-east-1:882641078759:certificate/b0b0013c-1af5-4f47-9ce4-dce434118314"


# Get the required variables
LOAD_BALANCER_ARN=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`ALBArn`].OutputValue' --output text)
TARGET_GROUP_ARN_TENANT1=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`LambdaTargetGroupArn`].OutputValue' --output text)
TARGET_GROUP_ARN_TENANT2=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_OPTIONAL_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`LambdaTargetGroupTenant2Arn`].OutputValue' --output text)
echo $TARGET_GROUP_ARN_TENANT1
# # Create the HTTPS listener
LISTENER_ARN=$(aws --profile $HUB_PROFILE elbv2 create-listener \
  --load-balancer-arn "$LOAD_BALANCER_ARN" \
  --protocol HTTPS \
  --port 443 \
  --ssl-policy ELBSecurityPolicy-2016-08 \
  --certificates CertificateArn="$SSL_CERTIFICATE_ARN" \
  --default-actions '[{
      "Type": "fixed-response",
      "FixedResponseConfig": {
        "ContentType": "text/html",
        "MessageBody": "<h1>404 - Page Not Found</h1>",
        "StatusCode": "404"
      }
    }]' \
  --query 'Listeners[0].ListenerArn' \
  --output text)

echo "HTTPS listener created with ARN: $LISTENER_ARN in HUB account $HUB_ACCOUNT_NUMBER"

# ## Configure the default action for the listener
RULE_ARN_TENANT1=$(aws --profile $HUB_PROFILE elbv2 create-rule --listener-arn "$LISTENER_ARN" --priority 1 --conditions Field=path-pattern,Values='/tenant1/invoke*' --actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN_TENANT1 --query 'Rules[0].RuleArn' --output text)
echo "Rule created for tenant1: $RULE_ARN_TENANT1"

RULE_ARN_TENANT2=$(aws --profile $HUB_PROFILE elbv2 create-rule --listener-arn "$LISTENER_ARN" --priority 2 --conditions Field=path-pattern,Values='/tenant2/invoke*' --actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN_TENANT2 --query 'Rules[0].RuleArn' --output text)
echo "Rule created for tenant2: $RULE_ARN_TENANT2"
