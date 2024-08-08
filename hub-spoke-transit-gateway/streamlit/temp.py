import io
import os
import re
import json
import time
import boto3
import base64
import string
import random
import requests
import streamlit as st
from botocore.client import Config
import PyPDF2
from urllib.parse import urlparse
import traceback
import logging
from botocore.exceptions import ClientError
logging.basicConfig(filename='streamlit_logs.log', level=logging.INFO)
logger = logging.getLogger(__name__)
from requests import request
final_file_uploaded_to_s3 = False
document_s3_uri = None

# Other Resource Variables
knowledge_base_s3_bucket = 'gl-demo'

logger.info("boto3 version:" + boto3.__version__)
# AWS Session and Clients Instantiation
session = boto3.Session(region_name='us-east-1')
#agent_client = boto3.client('bedrock-agent-runtime')
agent_client = boto3.client('bedrock-agent',region_name='us-east-1')
#s3_client = boto3.client('s3',region_name='us-east-1',config=boto3.session.Config(signature_version='s3v4',))
s3_client = boto3.client('s3',region_name='us-east-1')
#textract_client = boto3.client('textract',region_name='us-east-1',config=boto3.session.Config(signature_version='s3v4',))
textract_client = boto3.client('textract',region_name='us-east-1')

region = session.region_name
bedrock_config = Config(connect_timeout=120, read_timeout=120, retries={'max_attempts': 0})
bedrock_agent_client = boto3.client("bedrock-agent-runtime",
                              region_name=region,
                              config=bedrock_config,
                                    )

# Streamlit CSS
custom_css = """
    <style>
        .text-with-bg {
        color: white;
            background-color: #1c2e4a; /* Change this to your desired background color */
            padding: 10px;
            border-radius: 5px;
        }
    </style>
"""

# Streamlit App Layout
st.set_page_config(
    page_title="Document Summarization and Q&A",
    page_icon="🧊",
    layout="wide",
)


st.title('GenAI Document Summarization and Q&A')
st.subheader('Powered by Amazon Bedrock')
st.info("Instructions: Upload the document. Text based documents are immediately available for interaction. For PDFs that contain images, an additional background text extraction/converstion step is performed. You will notice an activity icon on the top right corner of the browser while the background processing is still in progress. After this processing is complete, you can begin interacting on the content in the uploaded file. To interact with a new file, refresh the page and then upload the new file.")

# Helper Functions
def show_pdf(uploaded_file):
    if uploaded_file is not None:
        file_contents = uploaded_file.getvalue()

        # Convert the file content to base64
        base64_pdf = base64.b64encode(file_contents).decode('utf-8')
        
        # Display the PDF
        pdf_display = f'<iframe src="data:application/pdf;base64,{base64_pdf}" width="500" height="500" type="application/pdf"></iframe>'
        st.markdown(pdf_display, unsafe_allow_html=True)

def invoke_kb_doc(query,document_s3_uri):
    logger.info("invoking kb")
    logger.info("query: ", query)
    logger.info("document_s3_uri: ", document_s3_uri)

    sourceType="S3"
    model_id = "anthropic.claude-3-sonnet-20240229-v1:0"

    model_arn = f'arn:aws:bedrock:{region}::foundation-model/{model_id}'
    agent_response="no response"
    if sourceType=="S3":
        agent_response = bedrock_agent_client.retrieve_and_generate(
            input={
                'text': query
            },
            retrieveAndGenerateConfiguration={
                'type': 'EXTERNAL_SOURCES',
                'externalSourcesConfiguration': {
                    'modelArn': model_arn,
                    "sources": [
                        {
                            "sourceType": sourceType,
                            "s3Location": {
                                "uri": document_s3_uri
                            }
                        }
                    ]
                }
            }
        )
    else:
        logger.info("in else")
    return agent_response['output']['text']
    #return agent_response
    
def is_pdf_image_based(s3_bucket, s3_key):
    """
    Determines if a PDF file stored in an S3 bucket is image-based or text-based.
    
    Args:
        s3_bucket (str): Name of the S3 bucket where the PDF file is stored.
        s3_key (str): Key (file path) of the PDF file in the S3 bucket.
        
    Returns:
        bool: True if the PDF is image-based, False if it is text-based.
    """
    s3 = boto3.client('s3')
    has_text = False
    has_images = False
    
    try:
        # Download the PDF file from S3
        pdf_obj = s3_client.get_object(Bucket=s3_bucket, Key=s3_key)
        pdf_bytes = pdf_obj['Body'].read()
        pdf_reader = PyPDF2.PdfReader(io.BytesIO(pdf_bytes))

        # Check if the PDF has any text
        has_text = False
        for page_num in range(len(pdf_reader.pages)):
            page = pdf_reader.pages[page_num]
            text = page.extract_text()
            if text.strip():
                has_text = True
                break
        
        if not has_text:
            # PDF has no text, so it's likely image-based
            return True
        
        # PDF has text, so check if it also has images
        has_images = False
        for page_num in range(len(pdf_reader.pages)):
            page = pdf_reader.pages[page_num]
            if '/XObject' in page['/Resources']:
                xObject = page['/Resources']['/XObject'].get_object()
                for obj in xObject:
                    if xObject[obj]['/Subtype'] == '/Image':
                        has_images = True
                        break
            if has_images:
                break
    except Exception as e:
        st.error(f"Error determining file contents: {e}")
    #     print(f"Exception: {type(e).__name__}")
    #     print(f"Exception message: {str(e)}")
        logger.info("Traceback:")
        logger.info(traceback.format_exc())

    logger.info("has_images: ", has_images)
    return has_images

# Extract text from a pdf file in an s3 bucket that has images using Amazon Textract
def extract_text_from_pdf(bucket_name, file_name):
    """
    Extracts text from a multi-page PDF file stored in an S3 bucket using Amazon Textract.
    
    Args:
        bucket_name (str): The name of the S3 bucket where the PDF file is stored.
        pdf_file_name (str): The name of the PDF file.
    
    Returns:
        dict: A dictionary containing the extracted text, with the page number as the key and the text as the value.
    """
    
    try:
        # Download the PDF file from S3
        pdf_bytes = s3_client.get_object(Bucket=bucket_name, Key=file_name)['Body'].read()
        
        # Start the asynchronous text detection process
        response = textract_client.start_document_text_detection(
            DocumentLocation={
                'S3Object': {
                    'Bucket': bucket_name,
                    'Name': file_name
                }
            }
        )
        
        # Get the job ID
        job_id = response['JobId']
        
        # Wait for the job to complete
        while True:
            get_document_text_detection_response = textract_client.get_document_text_detection(JobId=job_id)
            if get_document_text_detection_response['JobStatus'] == 'SUCCEEDED':
                break
            
        # Extract the text from the response
        extracted_text = ''
        for page in get_document_text_detection_response['Blocks']:
            if page['BlockType'] == 'LINE':
                extracted_text += page['Text'] + '\n'
        
        return extracted_text
    
    except ClientError as e:
        logger.info(f"Error extracting text from PDF: {e}")
        logger.info("Traceback:")
        logger.info(traceback.format_exc())

        return {}


def write_text_to_s3(text, bucket_name, file_name_with_extracted_text):
    """
    Writes the extracted text to a file in an S3 bucket.
    
    Args:
        text (str): The text to be written to the file.
        bucket_name (str): The name of the S3 bucket.
        file_name (str): The name of the file to be created in the S3 bucket.
    """
    
    try:
        # Create the file object
        file_obj = io.BytesIO(text.encode())
        
        # Upload the file to S3
        s3_client.upload_fileobj(file_obj, bucket_name, file_name_with_extracted_text)
        
        logger.info(f"Text extracted from PDF file written to S3 bucket '{bucket_name}' as '{file_name_with_extracted_text}'.")
    except ClientError as e:
        logger.info(f"Error writing text to S3 bucket: {e}")
        logger.info("Traceback:")
        logger.info(traceback.format_exc())



def main():
    print("-----------Main called--------")
    global final_file_uploaded_to_s3
    global document_s3_uri
    # Main Execution Block
    if not "valid_inputs_received" in st.session_state:
        st.session_state["valid_inputs_received"] = False
        logger.info(st.session_state)


    # --- Knowledge Base Update ---
    st.subheader("Upload File to interact with")
    uploaded_file = st.file_uploader("Upload Document", type=["csv", "doc", "docx", "htm", "html", "md", "pdf", "txt", "xls", "xlsx"])

    #If file is uploaded from browser, but not yet uploaded to S3.
    if uploaded_file is not None and ("document_s3_uri" not in st.session_state):
        with st.expander("Uploaded File 📁"):
            show_pdf(uploaded_file)

        file_details = {"FileName": uploaded_file.name, "FileType": uploaded_file.type}
        file_name = "legal-usecase/" + file_details["FileName"]
        logger.info("uploaded_file.type: ", uploaded_file.type)
        # Display the contents of the file (for text-based formats like txt, pdf, docx)
        if uploaded_file.type == "text/plain":
            text = uploaded_file.read()
            st.write("Content:")
            st.write(text.decode("utf-8"))  # Decode bytes to string for display

        logger.info("Uploading document to Amazon S3")
        file_contents = uploaded_file.getvalue()

        try:
            # Wrap the bytes content in an in-memory file-like object
            file_obj = io.BytesIO(file_contents)
            st.info(f"Uploading file to S3 bucket '{knowledge_base_s3_bucket}' as '{file_name}'")
            s3_client.upload_fileobj(file_obj, knowledge_base_s3_bucket, file_name)
            document_s3_uri = f's3://{knowledge_base_s3_bucket}/{file_name}'
            if uploaded_file.type == 'application/pdf':
                is_pdf_image_based_val = is_pdf_image_based(knowledge_base_s3_bucket,file_name)
                logger.info(is_pdf_image_based_val)
                if is_pdf_image_based_val:
                    st.info("Images detected in PDF file. Converting image to text..")
                    text = extract_text_from_pdf(knowledge_base_s3_bucket,file_name)
                    #print(text)
                    file_name_with_extracted_text = file_name+'_extracted_text'
                    write_text_to_s3(text, knowledge_base_s3_bucket, file_name_with_extracted_text)
                    st.success(f"Extracted text from images in PDF to '{knowledge_base_s3_bucket}' as '{file_name_with_extracted_text}'")
                    document_s3_uri = f's3://{knowledge_base_s3_bucket}/{file_name_with_extracted_text}'
            if "document_s3_uri" not in st.session_state:
                st.session_state["document_s3_uri"] = document_s3_uri
                st.info(f"File uploaded successfully to S3 bucket '{document_s3_uri}'")
            logger.info(st.session_state["document_s3_uri"])
        except Exception as e:
            st.error(f"Error uploading file to S3: {e}")
            logger.info("Traceback:")
            logger.info(traceback.format_exc())
        finally:
            file_obj.close()  # Close the file-like object after upload
    
    # Create a form
    with st.form("my_form"):
        st.markdown("""
        #### Sample questions:

        - 'Summarize this document'
        - 'Summarize the document in subsections' 
        - 'Is there anything ambiguous in this contract?'
        - 'You are an assistant to a legal counsel. What content in this document needs a deeper review?'
        """)

        query = st.text_input("User Input", value="", placeholder="What can GenAI help you with?", label_visibility="visible")
        agent_response = None  # Initialize agent_response variable
        submit_button = st.form_submit_button("Submit")

    # Check if the submit button was clicked
    if submit_button:
        if not query.strip():
            st.error("Please ask a question.")
        elif "document_s3_uri" not in st.session_state:
            st.error("No file uploaded. Please upload a file.")
        else:
            st.subheader("GenAI response")
            logger.info(query)
            agent_response = invoke_kb_doc(query, st.session_state["document_s3_uri"])
            if agent_response is not None:
                st.write(agent_response)
                logger.info(agent_response)
            else:
                st.error("No response generated")


# Call the main function to run the app
if __name__ == "__main__":
    main()
