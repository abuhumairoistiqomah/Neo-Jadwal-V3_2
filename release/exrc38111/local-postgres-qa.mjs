import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import fs from 'node:fs';
const db=await PGlite.create({extensions:{pgcrypto}});
await db.exec(`CREATE EXTENSION pgcrypto; CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role; CREATE SCHEMA auth; CREATE SCHEMA storage;
CREATE TABLE auth.users(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), email text);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT coalesce(nullif(current_setting('request.jwt.claim.sub',true),''),(coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb->>'sub'))::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon,authenticated,service_role; GRANT EXECUTE ON FUNCTION auth.uid() TO PUBLIC;
CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
CREATE TABLE storage.objects(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),bucket_id text REFERENCES storage.buckets(id),name text,metadata jsonb,created_at timestamptz DEFAULT now(),updated_at timestamptz DEFAULT now()); ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon,authenticated,service_role;
GRANT USAGE ON SCHEMA public TO anon,authenticated,service_role;`);
const root='supabase/migrations';
for(const file of fs.readdirSync(root).sort()){
 if(/verify|verifier|smoke|diagnos/i.test(file))continue;
 try{await db.exec(fs.readFileSync(root+'/'+file,'utf8')); console.log('OK',file);}
 catch(e){console.log('FAIL',file,e.message,e.detail||'',e.where||''); try{await db.exec('ROLLBACK');}catch{}; throw e;}
}
await db.exec(`INSERT INTO auth.users(email) VALUES('synthetic@example.invalid'); INSERT INTO public.user_profiles(user_id,display_name) SELECT id,'TRACE staff' FROM auth.users; INSERT INTO public.user_roles(user_id,role) SELECT id,'ADMIN' FROM auth.users;`);
for(const filename of ['202612220001_v4_1_exrc38111_attendance_verify.sql','202612220001_v4_1_exrc38111_attendance_smoke_rollback.sql']){
 try{const rs=await db.exec(fs.readFileSync('supabase/verifiers/'+filename,'utf8')); console.log('VERIFY',filename,JSON.stringify(rs.map(r=>r.rows))); }
 catch(e){console.log('SMOKE_FAIL',filename,e.message,e.detail||'',e.where||'');throw e;}
}
await db.close();
