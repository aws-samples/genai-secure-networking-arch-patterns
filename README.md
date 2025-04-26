# Multi-tenant Hub and Spoke Network Architecture Patterns for Generative AI Applications
When scaling generative AI use cases across the teams and LOBs in your organization, you may find it challenging to abstract and reuse common concerns such as multi-tenancy, isolation, authentication, authorization, secure networking, rate limiting, caching and more.

In this repositiory and the accompanying two-part blog series, we discuss hub-and-spoke architecture pattern for building multi-tenant and multi-account architecture supporting those abstractions for shared services across use cases and teams that will help create secure, scalable and reliable Generative AI systems.

In [part-1](hub-spoke-transit-gateway/README.md), we will discuss how to architect a scalable and secure centralized hub account for platform abstractions and spoke accounts for tenants using AWS Transit Gateway for cross-account interoperability. Where possible, we leverage VPC endpoints and private networks for accessing AWS services as our first-class citizen.

In [part-2](hub-spoke-private-link/README.md) , we show how to achieve cross-VPC connectivity using resource VPC endpoints, powered by AWS Private Link. We deploy a LLM Gateway built using LiteLLM library, an open-source library that provides a unified interface to various backend models including those hosted an Amazon Bedrock and Amazon SageMaker real-time inference endpoints. We share this LLM Gateway privately across VPCs using the resource VPC endpoints.


