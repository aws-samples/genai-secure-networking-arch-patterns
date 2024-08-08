from flask import Flask, request
import boto3
from botocore.exceptions import ClientError
import os
from litellm import completion, exceptions
import logging
import json
import time
import urllib.request
from jose import jwk, jwt
from jose.utils import base64url_decode

aws_region = os.environ.get('AWS_REGION_NAME')

# Create a Flask app
app = Flask(__name__)

# Configure logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

def get_jwks_keys():
    
    jwks_ssm_parameter = os.environ['JWKS_SSM_PARAMETER']
    ssm_client = boto3.client('ssm', region_name=aws_region)
    response = ssm_client.get_parameter(Name=jwks_ssm_parameter)

    # Get the parameter value, convert to python dictionary and return keys
    parameter_value_str = response['Parameter']['Value']
    jwks = json.loads(parameter_value_str)
    keys = jwks['keys']
    
    return keys

def validate_token(token):

    # # Use if application has internet access to retrieve JWKS
    # cognito_user_pool = os.environ['COGNITO_USER_POOL_ID']
    # keys_url = 'https://cognito-idp.{}.amazonaws.com/{}/.well-known/jwks.json'.format(aws_region, cognito_user_pool)
    # with urllib.request.urlopen(keys_url) as f:
    #     response = f.read()
    # keys = json.loads(response.decode('utf-8'))['keys']

    # Get JWKS from SSM Parameter
    keys = get_jwks_keys()
    
    # get the kid from the headers prior to verification
    headers = jwt.get_unverified_headers(token)
    kid = headers['kid']

    # search for the kid in the downloaded public keys
    key_index = -1
    for i in range(len(keys)):
        if kid == keys[i]['kid']:
            key_index = i
            break

    if key_index == -1:
        print('Public key not found in jwks.json')
        return False

    # construct the public key
    public_key = jwk.construct(keys[key_index])

    # get the last two sections of the token,
    # message and signature (encoded in base64)
    message, encoded_signature = str(token).rsplit('.', 1)

    # decode the signature
    decoded_signature = base64url_decode(encoded_signature.encode('utf-8'))

    # verify the signature
    if not public_key.verify(message.encode("utf8"), decoded_signature):
        print('Signature verification failed')
        return False

    print('Signature successfully verified')

    # since we passed the verification, we can now safely
    # use the unverified claims
    claims = jwt.get_unverified_claims(token)

    # additionally we can verify the token expiration
    if time.time() > claims['exp']:
        print('Token is expired')
        return False

    # and the Audience  (use claims['client_id'] if verifying an access token)
    if claims['token_use'] != "id":
        print('Only ID Token is accepted')
        return False

    # now we can use the claims
    print(claims)
    return claims

def get_tenant_account_mapping(tenant_id):

    ddb_table_name = os.environ.get('DDB_TABLE_NAME')
    dynamodb = boto3.resource('dynamodb')
    table = dynamodb.Table(ddb_table_name)
    response = table.get_item(
        Key={
            "tenant_id": tenant_id
        },
        ProjectionExpression='account_id'
    )
    return response['Item']['account_id']


def assume_cross_account_role(account_id, role_name):
    # Create an STS client
    sts_client = boto3.client('sts', region_name=aws_region, endpoint_url=f'https://sts.{aws_region}.amazonaws.com')
    try:
        # Assume the cross-account role
        assumed_role_object = sts_client.assume_role(
            RoleArn=f"arn:aws:iam::{account_id}:role/{role_name}",
            RoleSessionName="BedrockAssumeRoleSession"
        )

        # Retrieve the temporary credentials
        credentials = assumed_role_object['Credentials']
        bedrock = boto3.client(
            service_name="bedrock-runtime",
            region_name=aws_region,
            aws_access_key_id=credentials['AccessKeyId'],
            aws_secret_access_key=credentials['SecretAccessKey'],
            aws_session_token=credentials['SessionToken'],
        )

        print(f"Successfully assumed role: {role_name} in account: {account_id}")

        return bedrock

    except ClientError as e:
        raise(f"Error assuming role: {e}")
        

@app.route('/', methods=['POST'])
def make_aws_api_call():

    # Extract the JWT token from the request
    try:
        token = request.headers.get('Authorization')
        token = token.replace("Bearer ", "")
        claims = validate_token(token)
        tenant_id = claims['custom:tenant_id']
    except Exception as e:
        logging.error(e)

    # Extract the LLM prompt from the request body, example request body looks like below
    '''
    {
        "prompt": "Your LLM prompt goes here",
        "model": "bedrock/anthropic.claude-3-sonnet-20240229-v1:0"
    }
    '''
    prompt = request.json.get('prompt')
    model = request.json.get('model')

    # Look up the AWS account ID from the tenant mapping Dynamodb table
    try:
        aws_account_id = get_tenant_account_mapping(tenant_id)
    except ClientError as e:
        message = e.response['Error']['Message']
        logging.error(f"Error retrieving account_id: {message}")
        return {"error": "No AWS Account Mapping for provided tenant ID"}, 400
    except Exception as e:
        logging.error(f"Error processing request: {str(e)}")
        return {"error": str(e)}, 500

    if aws_account_id is None:
        return "No AWS Account Mapping for this tenant ID", 400

    # Assume the role in the AWS account
    bedrock_role = os.environ.get('BEDROCK_ROLE')
    bedrock = assume_cross_account_role(aws_account_id, bedrock_role)

    # Call litellm
    try:
        response = completion(
            model=model,
            messages=[{ "content": prompt,"role": "user"}],
            aws_bedrock_client=bedrock,
        )
        response = (response['choices'][0]['message']['content'])
        return response
    except exceptions.PermissionDeniedError:
        return f"You don't have access to model {model} in account {aws_account_id}", 403
    except Exception as error:
        raise error

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=False)