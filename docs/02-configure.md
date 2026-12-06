# What to configure first

Do these once. The examples call your APEX workspace schema `MCA_DEMO`: use your own schema name wherever
you see it.

## 1. Oracle Java (as ADMIN)

`SEM_MATCH` and `UPDATE_RDF_GRAPH` need Oracle Java, which Autonomous AI Database leaves off by default.
In Database Actions > SQL, signed in as ADMIN:

```sql
BEGIN
   DBMS_CLOUD_ADMIN.ENABLE_FEATURE(feature_name => 'JAVAVM');
END;
/
```

Then restart the database from the OCI console (Autonomous AI Database details > More actions > Restart).
Java finishes installing during the restart. Check it:

```sql
SELECT status, version FROM DBA_REGISTRY WHERE comp_id = 'JAVAVM';  -- expect VALID
```

Without it, the first `SEM_MATCH` or `UPDATE_RDF_GRAPH` fails with an error that mentions Java
(ORA-29538). Creating the network, the RDF views and the inferred graph works without it; querying does not.

## 2. Grants for your schema (as ADMIN)

```sql
GRANT CREATE VIEW TO MCA_DEMO;
ALTER USER MCA_DEMO QUOTA UNLIMITED ON DATA;
```

A schema created with an APEX workspace usually has the rest (tables, procedures, sequences, types).
To run the kit in Database Actions as `MCA_DEMO`, REST-enable the user (Database Actions > Administration >
Database Users > MCA_DEMO > Enable REST), or use APEX SQL Workshop instead.

## 3. A Generative AI service (pages 4, 6, 7 and 8)

The app calls the model through an APEX workspace service, so the app itself holds no keys.

1. In OCI, have access to OCI Generative AI in a region that offers the model you want (the demo was
   tested with `google.gemini-2.5-flash`), and an API signing key for a user allowed to use it.
2. In APEX: App Builder > Workspace Utilities > Web Credentials. Create a credential of type
   **OCI Native Authentication** with the user OCID, tenancy OCID, private key and fingerprint.
3. Workspace Utilities > Generative AI Services > Create. Provider **OCI Generative AI**, your region's
   endpoint, the compartment OCID, the model, and the credential from step 2.
4. Set the service's **Static ID to `mca-genai`**. The app uses this one by default.

Every Generative AI service in the workspace also appears in the model picker on pages 4, 6, 7 and 8, so you
can add more (Llama, Grok, ...) to compare them. To use another Static ID as the default, change
`c_default_service` in `app/ask-setup.sql` and the default of the model item on pages 4 and 6.

Gemini 2.5 models "think" by default. The app turns thinking off for Gemini services (reasoning effort
`none`): with it on, the longer query-writing prompts were slow and some failed after about 18 seconds.

## 4. A vector provider (page 5)

1. Workspace Utilities > Vector Providers > Create. Provider **OCI Generative AI**, an embedding model (the
   demo was tested with `cohere.embed-v4.0`), the same credential.
2. Set its **Static ID to `mca-embed`**, or change `c_embed_service` in `app/setup.sql`.

## 5. Tools on your machine

- **SQLcl 26.x**, to import the APEXlang source (`apex import`). Connect it to your schema with the
  database wallet (download it from the OCI console: Database connection > Download wallet).
- Optional: Python 3, only to regenerate pages 1 to 5 and 11 to 14 with the scripts in `app/build`.

Menu names above are from APEX 26.2; earlier releases may word them slightly differently.
