import streamlit as st
import boto3
from botocore.exceptions import ClientError
import hmac, hashlib, base64
import requests
import json
import jwt
from streamlit.web.server.websocket_headers import _get_websocket_headers
import argparse

st.set_page_config(page_title="Bedrock with TGW")
st.title("Amazon Bedrock - Hub & Spoke with TGW Demo")

#Optional step - Pass https domain name to test https listener. If not argument is passed, the DNS name of the Application load balancer is used to send a http request.
parser = argparse.ArgumentParser()
parser.add_argument('--ALBEndpoint', type=str, default='None', help='The HTTP or HTTPS URL of DNS name of the ALB')
args = parser.parse_args()
ALBHost = args.ALBEndpoint
print("ALBHost:", ALBHost)

def getRegion():
    imds_root = "http://169.254.169.254"
    imds_token_url = f"{imds_root}/latest/api/token"
    imds_identity_url = f"{imds_root}/latest/dynamic/instance-identity/document"

    try:
        # Get the IMDSv2 token
        token_response = requests.put(imds_token_url, headers={"X-aws-ec2-metadata-token-ttl-seconds": "300"}, timeout=5)
        token = token_response.text

        # Get the instance identity document
        identity_headers = {"X-aws-ec2-metadata-token": token}
        identity_response = requests.get(imds_identity_url, headers=identity_headers, timeout=5, verify=False)
        identity_response.raise_for_status()
        instance_identity = identity_response.json()
        region = instance_identity.get("region")
        return region
    except requests.exceptions.RequestException as e:
        print(f"Error retrieving instance region: {e}")
        return None


region = getRegion()

def getValuesFromCFStack(cfKey):
    cf_client = boto3.client('cloudformation', region_name=region)
    stack_name = 'TGW-GenAI-Hub-Stack'
    response = cf_client.describe_stacks(StackName=stack_name)
    outputs = response['Stacks'][0]['Outputs']
    for output in outputs:
        if output['OutputKey'] == cfKey :
            return output['OutputValue']


def getClientSecret(user_pool_id, client_id):
    # Create a Cognito Identity Provider client
    cognito_idp = boto3.client('cognito-idp', region_name=region)
    response = cognito_idp.describe_user_pool_client(
        UserPoolId=user_pool_id,
        ClientId=client_id
    )
    client_secret = response['UserPoolClient']['ClientSecret']
    return client_secret

#Util for troubleshooting
def printHeadersSessionState():
    #headers = _get_websocket_headers()
    headers = st.context.headers
    # Print all headers
    print("--- Headers ---")
    for header, value in headers.items():
        print(f"{header}: {value}")
    print("---------------")

    print("--- st.sess ---")
    for key, value in st.session_state.items():
        print(f"{key}: {value}")
    print("---------------")


def getSecretHash(username, clientId, clientSecret):
    message = bytes(username+clientId,'utf-8') 
    key = bytes(clientSecret,'utf-8') 
    secret_hash = base64.b64encode(hmac.new(key, message, digestmod=hashlib.sha256).digest()).decode() 
    print("SECRET HASH:",secret_hash)
    return secret_hash

def login(username, password):

    cognito_user_pool_id = getValuesFromCFStack('CognitoUserPoolId')
    cognito_user_pool_client_id = getValuesFromCFStack('CognitoUserPoolClientId')
    print("cognito_user_pool_id - ", cognito_user_pool_id)
    print("cognito_user_pool_client_id - ", cognito_user_pool_client_id)
    client_secret = getClientSecret(cognito_user_pool_id, cognito_user_pool_client_id)
    secret_hash=getSecretHash(username, cognito_user_pool_client_id, client_secret)   

    # Create a Cognito Identity Provider client
    cognito_idp_client = boto3.client('cognito-idp', region_name=region)
    try:
        # Initiate the authentication flow
        response = cognito_idp_client.initiate_auth(
            AuthFlow='USER_PASSWORD_AUTH',
            AuthParameters={
                'USERNAME': username,
                'PASSWORD': password,
                'SECRET_HASH': secret_hash  # Replace with your secret hash
            },
            ClientId=cognito_user_pool_client_id
        )
        print("response - ", response)

        # Check if additional challenges are required (e.g., MFA)
        if 'ChallengeName' in response:
            challenge_name = response['ChallengeName']
            if challenge_name == 'NEW_PASSWORD_REQUIRED':
                # Handle the new password challenge
                new_password = 'abcdedf'
                response = cognito_idp_client.respond_to_auth_challenge(
                    ChallengeName=challenge_name,
                    ChallengeResponses={
                        'USERNAME': username,
                        'NEW_PASSWORD': new_password
                    },
                    ClientId=cognito_user_pool_client_id
                )
            elif challenge_name == 'SMS_MFA':
                # Handle the SMS MFA challenge
                mfa_code = input('Enter the SMS MFA code: ')
                response = cognito_idp_client.respond_to_auth_challenge(
                    ChallengeName=challenge_name,
                    ChallengeResponses={
                        'USERNAME': username,
                        'SMS_MFA_CODE': mfa_code
                    },
                    ClientId=cognito_user_pool_client_id
                )
            else:
                print(f'Unsupported challenge: {challenge_name}')
                return

        # Extract the tokens from the successful authentication response
        id_token = response['AuthenticationResult']['IdToken']
        access_token = response['AuthenticationResult']['AccessToken']
        st.session_state.logged_in = True
        st.session_state.id_token = id_token
        st.session_state.access_token = access_token
        st.session_state.user = username
        st.success("Logged in successfully!")
    except ClientError as e:
        error_code = e.response['Error']['Code']
        error_message = e.response['Error']['Message']
        print(f'Error: {error_code} - {error_message}')
        st.error("Login failed")
        st.error(f'Error: {error_code} - {error_message}')

def reloadPage():
    print("****reloading page****")
    st.rerun()

# Define the logout function
def logout():
    st.session_state.logged_in = False
    st.success("Logged out successfully!")
    reloadPage()

# Get tenant mapping details from DynamoDB table for the current logged-in user
def loadTenantMappings():
    tenantId = ""
    access_token = st.session_state.access_token
    cognito_idp_client = boto3.client('cognito-idp', region_name=region)
    userAttributesResponse = cognito_idp_client.get_user(AccessToken=access_token)
    user_attributes = userAttributesResponse.get('UserAttributes', [])
    for attribute in user_attributes:
        if attribute['Name'] == 'custom:tenant_id':
            tenantId = attribute['Value']
            st.session_state.tenantId = tenantId

    tenantMappingLookUpTable = getValuesFromCFStack('MappingDynamoDBTable')
    dynamoDB_client = boto3.client('dynamodb', region_name=region)
    tenant_mapping_response = dynamoDB_client.get_item(TableName=tenantMappingLookUpTable, Key={'tenant_id': {'S': tenantId}})
    tenant_mapping = tenant_mapping_response['Item']
    st.session_state.tenant_mapping = tenant_mapping

def queryLLM(query):
    uri = st.session_state.tenant_mapping['llm_uri']['S']
    LLMresponse = "None"
    global ALBHost

    # If an ALBHost is not passed, then derive host from CF output.
    if ALBHost == 'None':
        ALBHost = "http://" + getValuesFromCFStack('ALBDNSName')
    url = ALBHost + '/' + uri
    #url = 'http://bedrock-genai-project-hub-alb-1330874301.us-east-1.elb.amazonaws.com/tenant1/invoke'
    print(url)
    #st.info(f"Sending this request to {url} based on llm_uri defined in DynamoDB mapping table for this user's tenantId ({st.session_state.tenantId})")

    headers = {
        'Authorization': f'Bearer {st.session_state.id_token}'
    }

    try:
        response = requests.post(url, data=query, headers=headers)
        print(f"Response status code: {response.status_code}")
        print(f"Response content: {response.content}")
        LLMresponse=response.content
    except requests.exceptions.RequestException as e:
        st.error(f"Error: {e}")
    return LLMresponse

# Define the home page
def home_page():
    col1, col2 = st.columns([4, 1])
    with col1:
        st.write("Welcome ", st.session_state.user)
    with col2:
        if st.button("Logout"):  # Display the "Logout" button in the second column
            logout()

    with st.form("questionForm"):
        query = st.text_input("Question", value="", placeholder="What can GenAI help you with?", label_visibility="visible")
        llm_response = None  # Initialize agent_response variable
        submit_button = st.form_submit_button("Submit")
    
    displayDNSName = "http://"+getValuesFromCFStack('ALBDNSName')
    # If ALBHost is passed then override displayDNSName
    if ALBHost != 'None':
        displayDNSName = ALBHost
    st.markdown(f"<span style='color: gray; font-size: 12px;'>User {st.session_state.user} has a tenant_id scope of **{st.session_state.tenantId}**. All requests for **{st.session_state.tenantId}** will be routed to {displayDNSName}/{st.session_state.tenant_mapping['llm_uri']['S']} url</span>", unsafe_allow_html=True)

    # Check if the submit button was clicked
    if submit_button:
        if not query.strip():
            st.error("Please ask a question.")
        else:
            processingPlaceHolder = st.empty()
            processingPlaceHolder.info("Processing...")
            agent_response = "Hello"
            try:
                agent_response = queryLLM(query)
                print("agent_response", agent_response)
                if agent_response is not None:
                    decoded_response = agent_response.decode(encoding='utf-8', errors='ignore')
                    st.write(decoded_response)
                    processingPlaceHolder.empty()
                else:
                    st.error("No response generated")
            except ClientError as e:
                error_code = e.response['Error']['Code']
                error_message = e.response['Error']['Message']
                print(f'Error: {error_code} - {error_message}')
                st.error(error_message)


# Define the login page
def login_page():
    st.header("Login")
    username_input = st.text_input("Username")
    password_input = st.text_input("Password", type="password")
    if st.button("Login"):
        login(username_input,password_input)
        if st.session_state.logged_in == True:
            # Reload the page to reflect the updated session state
            reloadPage()

# Check the authentication state and render the appropriate page
if 'logged_in' in st.session_state and st.session_state.logged_in:
    printHeadersSessionState()
    loadTenantMappings()
    home_page()
else:
    printHeadersSessionState()
    login_page()