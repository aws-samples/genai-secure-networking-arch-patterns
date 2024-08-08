# Hub and Spoke Architecture using Transit Gateway

This repository and accompaning blog post demonstrate how to implement a hub and spoke architecture for serving LLM requests using Transit Gateway

![Hub and Spoke Architecture](GenAI-Arch-Patterns-Hub-and-Spoke-TGW-Part1.png)

## Deployment Steps
The deployment consists of 3 sections
1.  Deploy resources and configure connectivity between hub and spoke accounts
2.  Validate connectivity from the client application in the hub account to the Bedrock model in the spoke account.
3. Optional Steps
    1.  Deploy a 2nd tenant in a new spoke account. We will validate requests for a user belonging to tenant 2 are routed to a model in this 2nd spoke account. 
    2.  Validate connectivity over a HTTPs endpoint. We will configure a HTTPS listener for the ALB and demonstrate how the client application can connect to the HTTPS listener

For detailed instructions and screenshots, refer to the blog post.

### Initial setup for deployment 
1. Setup AWS CLI profiles for "hub-account" and "spoke-account"
2. Change directory to `genai-secure-patterns/hub-spoke-transit-gateway/scripts`
3. Update `setenv.sh`. Set SPOKE_ACCOUNT_NUMBER, HUB_ACCOUNT_NUMBER, KEY_PAIR_NAME variables

### 1. Deploy resources and configure connectivity between hub and spoke accounts.
1. Deploy stacks `./deployHubAndSpokeStacks.sh`
5. Accept Transit Gateway sharing in spoke account `./acceptResourceShare.sh`
6. Create a VPC Transit Gateway attachment in the spoke account `./createTGWAttachment.sh`
7. Update routing tables to allow ingress and egress traffic between the provider hub VPC and spoke VPC `./updateRoutesToTGW.sh`
8. Insert a mapping record in a DynamoDB table `./addTenantMapping.sh`
9. Retrieve the public keys used to sign the Cognito JWT and save to an SSM Parameter `./addCognitoKeys.sh`
10. Create a Cognito user and add the associated tenant ID to the user’s attribute `./createCognitoUser.sh`

### 2. Validate connectivity from client application in the hub account to the bedrock model in the tenant account
1. SSH into the EC2 instance in the Hub account
2. Clone the repository to a directory.
3. Setup the Streamlit environment and run the application.
```
cd genai-secure-patterns/hub-spoke-transit-gateway/streamlit
source ./setup-streamlit-env.sh
streamlit run invokeBedrockBackend.py
```

4. Launch a browser and navigate to the “External URL” of the streamlit application
5. Login using the credentials of the Cognito user created in Section 1.
6. Ask the model a question.
7. Check the bedrock model invocation logs in the spoke account to validate the request was serviced in the spoke account.

### 3.a Optional steps – Configure resources for a 2nd tenant.
1. Setup AWS CLI profiles for "spoke2-account"
1. Update variables in `genai-secure-patterns/hub-spoke-transit-gateway/scripts/setenv.sh`. Set SPOKE2_ACCOUNT_NUMBER, SPOKE2_PROFILE variables
1. Set USER_EMAIL and PASSWORD variables for a 2nd user in `genai-secure-patterns/hub-spoke-transit-gateway/scripts/optional/deployStacks_tenant2.sh`
1. Change directory to `genai-secure-patterns/hub-spoke-transit-gateway/scripts/optional`
1. Deploy stacks and update configurations. Run `./deployStacks_tenant2.sh`. This script encapsulates all the steps executed in multiple scripts from Section 1.
1. Repeat steps from Section 2 to validate the invocation for the user with tenant2 association. 

### 3.b Optional steps – Configure a HTTPS listener for the ALB.
1.	In the hub account, request a public certificate for the domain using ACM. Ensure the certificate enters an “Issued” status. If you already have a certificate for the domain, import the certificate.
2.  Edit `createHTTPSListener.sh` to update the placeholder for `SSL_CERTIFICATE_ARN` variable.
3.  Run `./createHTTPSListener.sh`
4.  Update the relevant DNS record of the domain name to point to the DNS name of the ALB.
5.  Validate HTTPS connectivity by passing the domain name as an argument to the Streamlit application
```
cd genai-secure-patterns/hub-spoke-transit-gateway/streamlit
source ./setup-streamlit-env.sh
streamlit run invokeBedrockBackend.py -- --ALBEndpoint <https://subdomain.your_domain.net>
```

### 3. Cleanup
Cleanup resources created for optional stack. Run this cleanup script if you have run steps from Section 3a or Section 3b
1.  Change directory `cd genai-secure-patterns/hub-spoke-transit-gateway/scripts/optional`.
2.	Run cleanup script `./cleanupOptionalStack.sh`

Cleanup main stack deployed in Section 1 and Section 2
1.  Change directory `cd genai-secure-patterns/hub-spoke-transit-gateway/scripts`.
2.	Run cleanup script `./cleanup.sh`
