WITH CORE_CUSTOMER_DATA AS (
    SELECT LOWER(TRIM(cu.PRIMARY_EMAIL)) AS EMAIL_KEY
         , c.PROFESSIONAL_DETAILS_SPECIALTY
         , c.POSITIONS_NAME
         , c.POSITIONS_TYPE
    FROM DEV_EDW_DBT_DB.DBT_STAGE.CORE_CUSTOMER_DETAILS c
    LEFT JOIN DEV_EDW_DBT_DB.DBT_STAGE.CORE_USERS cu ON cu.spear_id = c.spear_id
    WHERE cu.PRIMARY_EMAIL IS NOT NULL
    -------------------------------------
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY EMAIL_KEY
        ORDER BY (c.POSITIONS_NAME IS NULL), (c.PROFESSIONAL_DETAILS_SPECIALTY IS NULL)
    ) = 1
),

DYNAMO_USER AS (
    SELECT LOWER(TRIM(EMAIL)) AS EMAIL_KEY
         , NAME
         , SPECIALTY_NAME AS SPECIALTY_NAME_RAW
         , POS_LABEL AS POS_LABEL_RAW
         -- normalize NGLX slugs to CORE display labels
         , CASE
             WHEN SPECIALTY_NAME = 'general-practitioner' THEN 'General Practitioner'
             WHEN SPECIALTY_NAME = 'pediatric-dentistry' THEN 'Pediatric Dentistry'
             WHEN SPECIALTY_NAME = 'oral-surgeon' THEN 'Oral Surgeon'
             WHEN SPECIALTY_NAME = 'oral-medicine' THEN 'Oral Medicine'
             ELSE INITCAP(NULLIF(TRIM(SPECIALTY_NAME), ''))
           END AS SPECIALTY_NAME
         , CASE
             WHEN POS_LABEL = 'assistant' THEN 'Dental Assistant'
             WHEN POS_LABEL = 'doctor-associate' THEN 'Associate'
             WHEN POS_LABEL = 'doctor-owner' THEN 'Owner'
             WHEN POS_LABEL = 'doctor-partner' THEN 'Partner'
             WHEN POS_LABEL = 'dso-admin' THEN 'DSO Administration'
             WHEN POS_LABEL = 'dso-exec' THEN 'DSO Executive'
             WHEN POS_LABEL = 'dso-regional-manager' THEN 'DSO Regional Manager'
             WHEN POS_LABEL = 'front-office' THEN 'Front Office Team'
             WHEN POS_LABEL = 'lab-tech' THEN 'Lab Technician'
             WHEN POS_LABEL = 'office-manager' THEN 'Office Manager'
             WHEN POS_LABEL = 'prof-relations-dir' THEN 'Professional Relationship Director (PRD)'
             WHEN POS_LABEL = 'treatment-coordinator' THEN 'Treatment Coordinator'
             WHEN POS_LABEL = 'univ-faculty' THEN 'University Faculty'
             ELSE INITCAP(NULLIF(TRIM(POS_LABEL), ''))
           END AS POS_LABEL
    FROM DEV_EDW_DBT_DB.DBT_STAGE.STG_DYNAMODB_ACCOUNT_USER
    WHERE EMAIL IS NOT NULL
    ---------------------------------------------------
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY EMAIL_KEY
        ORDER BY (POS_LABEL_RAW IS NULL), (SPECIALTY_NAME_RAW IS NULL)
    ) = 1
),

DYNAMO_PRACTICE_MEMBER AS (
    SELECT LOWER(TRIM(EMAIL)) AS EMAIL_KEY
         , NAME
         , SPECIALTY AS SPECIALTY_RAW
         , POSITION AS POSITION_RAW
         , ROLE
         -- same NGLX slug -> CORE label normalization as DYNAMO_USER
         , CASE
             WHEN SPECIALTY = 'general-practitioner' THEN 'General Practitioner'
             WHEN SPECIALTY = 'pediatric-dentistry' THEN 'Pediatric Dentistry'
             WHEN SPECIALTY = 'oral-surgeon' THEN 'Oral Surgeon'
             WHEN SPECIALTY = 'oral-medicine' THEN 'Oral Medicine'
             ELSE INITCAP(NULLIF(TRIM(SPECIALTY), ''))
           END AS SPECIALTY
         , CASE
             WHEN POSITION = 'assistant' THEN 'Dental Assistant'
             WHEN POSITION = 'doctor-associate' THEN 'Associate'
             WHEN POSITION = 'doctor-owner' THEN 'Owner'
             WHEN POSITION = 'doctor-partner' THEN 'Partner'
             WHEN POSITION = 'dso-admin' THEN 'DSO Administration'
             WHEN POSITION = 'dso-exec' THEN 'DSO Executive'
             WHEN POSITION = 'dso-regional-manager' THEN 'DSO Regional Manager'
             WHEN POSITION = 'front-office' THEN 'Front Office Team'
             WHEN POSITION = 'lab-tech' THEN 'Lab Technician'
             WHEN POSITION = 'office-manager' THEN 'Office Manager'
             WHEN POSITION = 'prof-relations-dir' THEN 'Professional Relationship Director (PRD)'
             WHEN POSITION = 'treatment-coordinator' THEN 'Treatment Coordinator'
             WHEN POSITION = 'univ-faculty' THEN 'University Faculty'
             ELSE INITCAP(NULLIF(TRIM(POSITION), ''))
           END AS POSITION
         , COUNT(*) OVER (PARTITION BY EMAIL_KEY) AS PRACTICE_CNT
    FROM DEV_EDW_DBT_DB.DBT_STAGE.STG_DYNAMODB_ORGANIZATION_PRACTICE_MEMBER
    WHERE EMAIL IS NOT NULL
    -----------------------------------
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY EMAIL_KEY
        ORDER BY (POSITION_RAW IS NULL), (ROLE IS NULL), (SPECIALTY_RAW IS NULL)
    ) = 1
),

JOINED_BASE AS (
    SELECT LOWER(TRIM(r.email)) AS EMAIL_KEY
         , r.position AS DBT_POSITION
         , r.specialty AS DBT_SPECIALTY
         , c.POSITIONS_NAME AS CORE_POSITION
         , c.PROFESSIONAL_DETAILS_SPECIALTY AS CORE_SPECIALTY
         , COALESCE(du.POS_LABEL, dpm.POSITION) AS DYNAMO_POSITION
         , COALESCE(du.SPECIALTY_NAME, dpm.SPECIALTY) AS DYNAMO_SPECIALTY
         , COALESCE(du.POS_LABEL, dpm.POSITION, c.POSITIONS_NAME) AS EXPECTED_POSITION
         , COALESCE(du.SPECIALTY_NAME, dpm.SPECIALTY, c.PROFESSIONAL_DETAILS_SPECIALTY) AS EXPECTED_SPECIALTY
         , CASE
             WHEN COALESCE(du.POS_LABEL, dpm.POSITION) IS NOT NULL THEN 'NGLX'
             WHEN c.POSITIONS_NAME IS NOT NULL THEN 'CORE'
           END AS EXPECTED_POSITION_SRC
         , CASE
             WHEN COALESCE(du.SPECIALTY_NAME, dpm.SPECIALTY) IS NOT NULL THEN 'NGLX'
             WHEN c.PROFESSIONAL_DETAILS_SPECIALTY IS NOT NULL THEN 'CORE'
           END AS EXPECTED_SPECIALTY_SRC
         , dpm.PRACTICE_CNT
    FROM DEV_EDW_DBT_DB.DBT_PRESENTATION.RPT_CUSTOMER_PROFILE r
    LEFT JOIN CORE_CUSTOMER_DATA c ON c.EMAIL_KEY = LOWER(TRIM(r.email))
    LEFT JOIN DYNAMO_USER du ON du.EMAIL_KEY = LOWER(TRIM(r.email))
    LEFT JOIN DYNAMO_PRACTICE_MEMBER dpm ON dpm.EMAIL_KEY = LOWER(TRIM(r.email))
    WHERE r.email IS NOT NULL
)

SELECT EMAIL_KEY
     , DBT_POSITION
     , CORE_POSITION
     , DYNAMO_POSITION
     , EXPECTED_POSITION
     , EXPECTED_POSITION_SRC
     , CASE
         WHEN CORE_POSITION IS NULL AND DYNAMO_POSITION IS NULL THEN 'BOTH_NULL'
         WHEN CORE_POSITION IS NULL THEN 'CORE_MISSING'
         WHEN DYNAMO_POSITION IS NULL THEN 'DYNAMO_MISSING'
         WHEN CORE_POSITION = DYNAMO_POSITION THEN 'MATCH'
         WHEN EQUAL_NULL(DBT_POSITION, CORE_POSITION) AND CORE_POSITION != DYNAMO_POSITION THEN 'DBT_USED_CORE_OVER_NGLX'
         ELSE 'MISMATCH'
       END AS POSITION_STATUS_CORE_VS_DYNAMO
     , DBT_SPECIALTY
     , CORE_SPECIALTY
     , DYNAMO_SPECIALTY
     , EXPECTED_SPECIALTY
     , EXPECTED_SPECIALTY_SRC
     , CASE
         WHEN CORE_SPECIALTY IS NULL AND DYNAMO_SPECIALTY IS NULL THEN 'BOTH_NULL'
         WHEN CORE_SPECIALTY IS NULL THEN 'CORE_MISSING'
         WHEN DYNAMO_SPECIALTY IS NULL THEN 'DYNAMO_MISSING'
         WHEN CORE_SPECIALTY = DYNAMO_SPECIALTY THEN 'MATCH'
         WHEN EQUAL_NULL(DBT_SPECIALTY, CORE_SPECIALTY) AND CORE_SPECIALTY != DYNAMO_SPECIALTY THEN 'DBT_USED_CORE_OVER_NGLX'
         ELSE 'MISMATCH'
       END AS SPECIALTY_STATUS_CORE_VS_DYNAMO
     , PRACTICE_CNT
FROM JOINED_BASE;