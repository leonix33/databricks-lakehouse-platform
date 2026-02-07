# Architecture Diagrams (Mermaid)

> These diagrams are structured for import into Miro or direct rendering in Markdown.

## 1) System Context

```mermaid
flowchart LR
  subgraph Gov[Gov Account]
    RS[Redshift]
    GS3[Gov S3 Base House]
  end

  subgraph Comm[Commercial Account]
    S3B[Bronze S3]
    S3S[Silver S3]
    S3G[Gold S3]
    S3U[Unstructured S3]
    S3I[Iceberg S3]
    DBX[Databricks Workspaces]
    UC[Unity Catalog]
  end

  RS -->|JDBC Extract| DBX
  GS3 -->|External Location| UC
  DBX -->|Write Raw| S3B
  S3B -->|Transform| S3S -->|Curate| S3G
  S3U -->|Metadata Pipeline| DBX
  S3I -->|Iceberg Tables| DBX
```

## 2) Structured Data Flow (Medallion)

```mermaid
flowchart LR
  RS[Gov Redshift] -->|Parallel JDBC| BR[Bronze]
  BR -->|Quality + Standardization| SI[Silver]
  SI -->|Aggregation + Optimization| GO[Gold]
  GO --> BI[BI/Analytics]
  GO --> ML[ML/AI]
```

## 3) Unstructured Data Flow

```mermaid
flowchart LR
  U[S3 Unstructured Bucket] -->|S3 Event| L[Lambda Metadata Processor]
  L --> DDB[DynamoDB Metadata Table]
  DDB --> DBX[Databricks Workflow]
  DBX --> SS[Silver Metadata Tables]
  DBX --> SG[Gold Feature Tables]
```

## 4) Unity Catalog Structure

```mermaid
flowchart TB
  M[Metastore]
  M --> G1[gov_raw]
  M --> C1[commercial_raw]
  M --> C2[commercial_silver]
  M --> C3[commercial_gold]

  C1 --> S1[iceberg]
  C2 --> S2[validated]
  C3 --> S3[analytics]
  C3 --> S4[ml_features]
```

## 5) Cross‑Account IAM Trust

```mermaid
flowchart LR
  GovRole[Gov Account Role]
  CommRole[Commercial External Location Role]
  UCMetastore[Unity Catalog Metastore Role]

  GovRole -->|AssumeRole + ExternalId| CommRole
  UCMetastore -->|Storage Credential| CommRole
```

## 6) CloudFormation Stack Orchestration

```mermaid
flowchart TB
  Master[master-stack.yaml]
  Master --> Net[databricks-workspaces.yaml]
  Master --> IAM[cross-account-iam.yaml]
  Master --> Lake[data-lake-buckets.yaml]

  Net --> VPC[VPC/Subnets]
  IAM --> Roles[IAM Roles/Policies]
  Lake --> Buckets[S3 Buckets]
  Lake --> Lambda[Metadata Lambda]
  Lake --> DDB[DynamoDB]
```

## 7) Issue → Resolution Map

```mermaid
flowchart LR
  I1[Lambda Timeouts] --> S1[Databricks Workflows]
  I2[S3 Metadata API Limit] --> S2[Athena UNLOAD Snapshot]
  I3[Cross-Account Access] --> S3[Cross-Account IAM + UC Locations]
  I4[Governance Fragmentation] --> S4[Unity Catalog]
```
