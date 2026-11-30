BEGIN;

CREATE OR REPLACE FUNCTION public.normalize_dp_staff_registration(_value text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO ''
AS $function$
  SELECT CASE
    WHEN upper(regexp_replace(normalize(btrim(coalesce(_value,'')), NFKC), '[[:space:]]+', '', 'g')) ~ '^[0-9./-]+$'
      THEN regexp_replace(upper(regexp_replace(normalize(btrim(coalesce(_value,'')), NFKC), '[[:space:]]+', '', 'g')), '[^0-9]', '', 'g')
    ELSE upper(regexp_replace(normalize(btrim(coalesce(_value,'')), NFKC), '[[:space:]]+', '', 'g'))
  END
$function$;

CREATE OR REPLACE FUNCTION public.normalize_dp_staff_name(_value text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO ''
AS $function$
  SELECT trim(regexp_replace(
    regexp_replace(lower(extensions.unaccent(normalize(btrim(coalesce(_value,'')), NFKC))), '[^[:alnum:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  ))
$function$;

CREATE TABLE public.dp_staff_import_batches (
  id uuid PRIMARY KEY REFERENCES public.import_batches(id) ON DELETE RESTRICT,
  reference_date date NOT NULL,
  imported_by uuid NOT NULL,
  operator_person text NOT NULL,
  operator_engagement uuid NOT NULL,
  imported_at timestamptz NOT NULL DEFAULT now(),
  payload_fingerprint text NOT NULL CHECK (payload_fingerprint ~ '^[0-9a-f]{64}$'),
  summary jsonb NOT NULL,
  status text NOT NULL DEFAULT 'imported' CHECK (status = 'imported')
);

CREATE TABLE public.dp_staff_import_rows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id uuid NOT NULL REFERENCES public.dp_staff_import_batches(id) ON DELETE RESTRICT,
  row_no integer NOT NULL CHECK (row_no >= 2),
  registration_raw text NOT NULL,
  registration_norm text NOT NULL,
  full_name text NOT NULL,
  normalized_name text NOT NULL,
  category text,
  qp_mec text,
  cargo text,
  function_label text,
  raw_lotacao text,
  employment_link text,
  no_analitico text,
  admission_date date,
  birth_date date,
  permuted text,
  permuta_with text,
  permuta_location text,
  permuta_since date,
  cpf_hmac text,
  person_id uuid REFERENCES public.institutional_persons(id) ON DELETE RESTRICT,
  cpf_status text NOT NULL CHECK (cpf_status IN ('valido','corrigido-modulo11','ausente','invalido')),
  validation_reason text,
  validation_details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (batch_id,row_no),
  UNIQUE (batch_id,registration_norm),
  CHECK ((cpf_status IN ('valido','corrigido-modulo11') AND cpf_hmac IS NOT NULL AND person_id IS NOT NULL)
      OR (cpf_status IN ('ausente','invalido') AND cpf_hmac IS NULL AND person_id IS NULL))
);

CREATE INDEX dp_staff_import_rows_registration_idx
  ON public.dp_staff_import_rows (registration_norm, created_at DESC);
CREATE INDEX dp_staff_import_rows_person_idx
  ON public.dp_staff_import_rows (person_id, created_at DESC)
  WHERE person_id IS NOT NULL;
CREATE INDEX dp_staff_import_rows_cpf_hmac_idx
  ON public.dp_staff_import_rows (cpf_hmac)
  WHERE cpf_hmac IS NOT NULL;

ALTER TABLE public.dp_staff_import_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dp_staff_import_rows ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dp_staff_import_batches, public.dp_staff_import_rows FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER dp_staff_import_batches_immutable
BEFORE UPDATE OR DELETE ON public.dp_staff_import_batches
FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE TRIGGER dp_staff_import_rows_immutable
BEFORE UPDATE OR DELETE ON public.dp_staff_import_rows
FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE OR REPLACE VIEW public.dp_staff_import_rows_current AS
SELECT DISTINCT ON (r.registration_norm)
  r.id, r.batch_id, b.reference_date, b.imported_at, r.row_no,
  r.registration_raw, r.registration_norm, r.full_name, r.normalized_name,
  r.category, r.qp_mec, r.cargo, r.function_label, r.raw_lotacao,
  r.employment_link, r.no_analitico, r.admission_date, r.birth_date,
  r.permuted, r.permuta_with, r.permuta_location, r.permuta_since,
  r.person_id, r.cpf_status, r.validation_reason, r.validation_details
FROM public.dp_staff_import_rows r
JOIN public.dp_staff_import_batches b ON b.id = r.batch_id
ORDER BY r.registration_norm, b.reference_date DESC, b.imported_at DESC, r.row_no DESC;

REVOKE ALL ON public.dp_staff_import_rows_current FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_import_dp_staff_snapshot(
  _batch_id uuid,
  _reference_date date,
  _rows jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_engagement uuid;
  v_person text;
  v_batch public.import_batches%ROWTYPE;
  v_existing public.dp_staff_import_batches%ROWTYPE;
  v_identity record;
  v_person_id uuid;
  v_fingerprint text;
  v_summary jsonb;
  v_total integer;
  v_new_people integer := 0;
  v_reused_people integer := 0;
  v_valid integer := 0;
  v_missing integer := 0;
  v_invalid integer := 0;
  v_corrected integer := 0;
  v_repeated_groups integer := 0;
  v_repeated_rows integer := 0;
  v_name_variant_groups integer := 0;
  v_name_conflict_groups integer := 0;
  v_validation_rows integer := 0;
BEGIN
  v_engagement := public.import_grant();
  v_person := public.current_person_id()::text;
  IF auth.uid() IS NULL OR v_person IS NULL THEN
    RAISE EXCEPTION 'dp-import:session-required';
  END IF;
  IF _batch_id IS NULL OR _reference_date IS NULL OR jsonb_typeof(_rows) <> 'array' THEN
    RAISE EXCEPTION 'dp-import:invalid-payload';
  END IF;

  SELECT * INTO v_batch
  FROM public.import_batches
  WHERE id = _batch_id;

  IF NOT FOUND OR v_batch.adapter_id <> 'dp-quadro-funcional' OR v_batch.adapter_version <> 2 THEN
    RAISE EXCEPTION 'dp-import:staged-batch-not-found';
  END IF;
  IF v_batch.operator <> auth.uid()
     OR v_batch.operator_person IS DISTINCT FROM v_person
     OR v_batch.operator_engagement IS DISTINCT FROM v_engagement THEN
    RAISE EXCEPTION 'dp-import:staged-batch-owner-mismatch';
  END IF;
  IF v_batch.source_sha256 !~ '^[0-9a-f]{64}$'
     OR v_batch.row_count <> jsonb_array_length(_rows) THEN
    RAISE EXCEPTION 'dp-import:staged-batch-integrity-failed';
  END IF;

  DROP TABLE IF EXISTS pg_temp.dp_staff_rows_stage;
  CREATE TEMP TABLE dp_staff_rows_stage (
    row_no integer PRIMARY KEY,
    registration_raw text NOT NULL,
    registration_norm text NOT NULL,
    full_name text NOT NULL,
    normalized_name text NOT NULL,
    category text,
    qp_mec text,
    cargo text,
    function_label text,
    raw_lotacao text,
    employment_link text,
    no_analitico text,
    admission_date date,
    birth_date date,
    cpf_digits text NOT NULL,
    pis_digits text NOT NULL,
    cpf_valid boolean NOT NULL DEFAULT false,
    cpf_hmac text,
    resolved_cpf_hmac text,
    person_id uuid,
    cpf_status text NOT NULL,
    validation_reason text,
    validation_details jsonb NOT NULL DEFAULT '{}'::jsonb,
    permuted text,
    permuta_with text,
    permuta_location text,
    permuta_since date
  ) ON COMMIT DROP;

  INSERT INTO pg_temp.dp_staff_rows_stage (
    row_no, registration_raw, registration_norm, full_name, normalized_name,
    category, qp_mec, cargo, function_label, raw_lotacao, employment_link,
    no_analitico, admission_date, birth_date, cpf_digits, pis_digits,
    permuted, permuta_with, permuta_location, permuta_since, cpf_status
  )
  SELECT
    x.row_no,
    btrim(x.registration_raw),
    public.normalize_dp_staff_registration(x.registration_raw),
    btrim(x.full_name),
    public.normalize_dp_staff_name(x.full_name),
    nullif(btrim(x.category),''),
    nullif(btrim(x.qp_mec),''),
    nullif(btrim(x.cargo),''),
    nullif(btrim(x.function_label),''),
    nullif(btrim(x.lotacao),''),
    nullif(btrim(x.employment_link),''),
    nullif(btrim(x.no_analitico),''),
    nullif(x.admission_date,'')::date,
    nullif(x.birth_date,'')::date,
    regexp_replace(coalesce(x.cpf,''), '[^0-9]', '', 'g'),
    regexp_replace(coalesce(x.pis,''), '[^0-9]', '', 'g'),
    nullif(btrim(x.permuted),''),
    nullif(btrim(x.permuta_with),''),
    nullif(btrim(x.permuta_location),''),
    nullif(x.permuta_since,'')::date,
    'invalido'
  FROM jsonb_to_recordset(_rows) AS x(
    row_no integer,
    registration_raw text,
    full_name text,
    category text,
    qp_mec text,
    cargo text,
    function_label text,
    lotacao text,
    employment_link text,
    no_analitico text,
    admission_date text,
    birth_date text,
    cpf text,
    pis text,
    permuted text,
    permuta_with text,
    permuta_location text,
    permuta_since text
  );

  SELECT count(*) INTO v_total FROM pg_temp.dp_staff_rows_stage;
  IF v_total <> v_batch.row_count OR EXISTS (
    SELECT 1 FROM pg_temp.dp_staff_rows_stage
    WHERE registration_norm = '' OR full_name = '' OR normalized_name = ''
  ) THEN
    RAISE EXCEPTION 'dp-import:row-contract-failed';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_temp.dp_staff_rows_stage
    GROUP BY registration_norm HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'dp-import:duplicate-registration';
  END IF;
  IF (SELECT count(*) FROM public.import_batch_rows WHERE batch_id = _batch_id) <> v_total
     OR EXISTS (
       SELECT 1
       FROM pg_temp.dp_staff_rows_stage s
       LEFT JOIN public.import_batch_rows staged
         ON staged.batch_id = _batch_id
        AND staged.line_ref = 'Servidores:' || s.row_no::text
       WHERE staged.id IS NULL
          OR staged.raw->>'matricula' IS DISTINCT FROM s.registration_raw
          OR staged.raw->>'nome' IS DISTINCT FROM s.full_name
     ) THEN
    RAISE EXCEPTION 'dp-import:staging-payload-mismatch';
  END IF;

  UPDATE pg_temp.dp_staff_rows_stage
  SET cpf_valid = (length(cpf_digits) = 11 AND public.technical_cpf_valid(cpf_digits));

  UPDATE pg_temp.dp_staff_rows_stage
  SET cpf_hmac = public.technical_cpf_hmac(cpf_digits),
      resolved_cpf_hmac = public.technical_cpf_hmac(cpf_digits),
      cpf_status = 'valido'
  WHERE cpf_valid;

  UPDATE pg_temp.dp_staff_rows_stage
  SET cpf_status = CASE WHEN cpf_digits = '' THEN 'ausente' ELSE 'invalido' END,
      validation_reason = CASE WHEN cpf_digits = '' THEN 'cpf-ausente' ELSE 'cpf-invalido' END
  WHERE NOT cpf_valid;

  WITH candidates AS (
    SELECT
      invalid.row_no AS invalid_row_no,
      min(valid.cpf_hmac) AS resolved_hmac,
      array_agg(DISTINCT valid.row_no ORDER BY valid.row_no) AS candidate_rows
    FROM pg_temp.dp_staff_rows_stage invalid
    JOIN pg_temp.dp_staff_rows_stage valid
      ON valid.cpf_valid
     AND left(invalid.cpf_digits,9) = left(valid.cpf_digits,9)
     AND invalid.normalized_name = valid.normalized_name
     AND (invalid.birth_date IS NULL OR valid.birth_date IS NULL OR invalid.birth_date = valid.birth_date)
     AND (invalid.pis_digits = '' OR valid.pis_digits = '' OR invalid.pis_digits = valid.pis_digits)
     AND (invalid.qp_mec IS NULL OR valid.qp_mec IS NULL OR upper(btrim(invalid.qp_mec)) = upper(btrim(valid.qp_mec)))
    WHERE NOT invalid.cpf_valid AND length(invalid.cpf_digits) = 11
      AND (
        (invalid.birth_date IS NOT NULL AND valid.birth_date IS NOT NULL AND invalid.birth_date = valid.birth_date)
        OR (invalid.pis_digits <> '' AND valid.pis_digits <> '' AND invalid.pis_digits = valid.pis_digits)
        OR (invalid.qp_mec IS NOT NULL AND valid.qp_mec IS NOT NULL AND upper(btrim(invalid.qp_mec)) = upper(btrim(valid.qp_mec)))
      )
    GROUP BY invalid.row_no
    HAVING count(DISTINCT valid.cpf_digits) = 1
       AND count(DISTINCT valid.normalized_name) = 1
       AND count(DISTINCT valid.birth_date) FILTER (WHERE valid.birth_date IS NOT NULL) <= 1
       AND count(DISTINCT valid.pis_digits) FILTER (WHERE valid.pis_digits <> '') <= 1
       AND count(DISTINCT upper(btrim(valid.qp_mec))) FILTER (WHERE valid.qp_mec IS NOT NULL AND btrim(valid.qp_mec) <> '') <= 1
       AND bool_and(
         (invalid.birth_date IS NULL OR valid.birth_date IS NULL OR invalid.birth_date = valid.birth_date)
         AND (invalid.pis_digits = '' OR valid.pis_digits = '' OR invalid.pis_digits = valid.pis_digits)
         AND (invalid.qp_mec IS NULL OR valid.qp_mec IS NULL OR upper(btrim(invalid.qp_mec)) = upper(btrim(valid.qp_mec)))
       )
  )
  UPDATE pg_temp.dp_staff_rows_stage target
  SET resolved_cpf_hmac = candidates.resolved_hmac,
      cpf_status = 'corrigido-modulo11',
      validation_reason = NULL,
      validation_details = jsonb_build_object('candidate_row_nos', candidates.candidate_rows)
  FROM candidates
  WHERE target.row_no = candidates.invalid_row_no;

  WITH conflicts AS (
    SELECT
      resolved_cpf_hmac,
      array_agg(row_no ORDER BY row_no) AS rows,
      count(DISTINCT normalized_name) AS names
    FROM pg_temp.dp_staff_rows_stage
    WHERE resolved_cpf_hmac IS NOT NULL
    GROUP BY resolved_cpf_hmac
    HAVING count(DISTINCT normalized_name) > 1
  )
  UPDATE pg_temp.dp_staff_rows_stage target
  SET validation_reason = coalesce(target.validation_reason, 'nome-divergente-para-cpf'),
      validation_details = target.validation_details || jsonb_build_object('name_conflict_row_nos', conflicts.rows)
  FROM conflicts
  WHERE target.resolved_cpf_hmac = conflicts.resolved_cpf_hmac;

  WITH valid_conflicts AS (
    SELECT
      left(cpf_digits,9) AS cpf_base,
      normalized_name,
      birth_date,
      pis_digits,
      upper(btrim(coalesce(qp_mec,''))) AS qpmec_norm,
      array_agg(row_no ORDER BY row_no) AS rows
    FROM pg_temp.dp_staff_rows_stage
    WHERE cpf_valid
    GROUP BY left(cpf_digits,9), normalized_name, birth_date, pis_digits, upper(btrim(coalesce(qp_mec,'')))
    HAVING count(DISTINCT cpf_digits) > 1
  )
  UPDATE pg_temp.dp_staff_rows_stage target
  SET validation_reason = coalesce(target.validation_reason, 'cpfs-validos-divergentes'),
      validation_details = target.validation_details || jsonb_build_object('candidate_row_nos', valid_conflicts.rows)
  FROM valid_conflicts
  WHERE target.row_no = ANY(valid_conflicts.rows);

  FOR v_identity IN
    SELECT DISTINCT ON (resolved_cpf_hmac) resolved_cpf_hmac, full_name
    FROM pg_temp.dp_staff_rows_stage
    WHERE resolved_cpf_hmac IS NOT NULL
    ORDER BY resolved_cpf_hmac, row_no
  LOOP
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('person-id:' || v_identity.resolved_cpf_hmac));
    SELECT i.person_id INTO v_person_id
    FROM public.institutional_person_identifiers i
    WHERE i.identifier_kind = 'cpf-hmac' AND i.value = v_identity.resolved_cpf_hmac;

    IF v_person_id IS NULL THEN
      INSERT INTO public.institutional_persons(actor_nature, display_name)
      VALUES ('pessoa-natural', v_identity.full_name)
      RETURNING id INTO v_person_id;
      INSERT INTO public.institutional_person_identifiers(person_id, identifier_kind, value)
      VALUES (v_person_id, 'cpf-hmac', v_identity.resolved_cpf_hmac);
      v_new_people := v_new_people + 1;
    ELSE
      v_reused_people := v_reused_people + 1;
    END IF;

    UPDATE pg_temp.dp_staff_rows_stage
    SET person_id = v_person_id
    WHERE resolved_cpf_hmac = v_identity.resolved_cpf_hmac;
  END LOOP;

  SELECT
    count(*) FILTER (WHERE cpf_status = 'valido'),
    count(*) FILTER (WHERE cpf_status = 'ausente'),
    count(*) FILTER (WHERE cpf_status = 'invalido'),
    count(*) FILTER (WHERE cpf_status = 'corrigido-modulo11'),
    count(*) FILTER (WHERE validation_reason IS NOT NULL)
  INTO v_valid, v_missing, v_invalid, v_corrected, v_validation_rows
  FROM pg_temp.dp_staff_rows_stage;

  SELECT count(*), coalesce(sum(n),0)
  INTO v_repeated_groups, v_repeated_rows
  FROM (
    SELECT count(*) AS n
    FROM pg_temp.dp_staff_rows_stage
    WHERE resolved_cpf_hmac IS NOT NULL
    GROUP BY resolved_cpf_hmac
    HAVING count(*) > 1
  ) repeated;

  SELECT count(*) INTO v_name_variant_groups
  FROM (
    SELECT resolved_cpf_hmac
    FROM pg_temp.dp_staff_rows_stage
    WHERE resolved_cpf_hmac IS NOT NULL
    GROUP BY resolved_cpf_hmac
    HAVING count(DISTINCT normalized_name) = 1 AND count(DISTINCT full_name) > 1
  ) variants;

  SELECT count(*) INTO v_name_conflict_groups
  FROM (
    SELECT resolved_cpf_hmac
    FROM pg_temp.dp_staff_rows_stage
    WHERE resolved_cpf_hmac IS NOT NULL
    GROUP BY resolved_cpf_hmac
    HAVING count(DISTINCT normalized_name) > 1
  ) conflicts;

  SELECT encode(extensions.digest(convert_to(coalesce(jsonb_agg(jsonb_build_object(
    'row_no',row_no,'registration_norm',registration_norm,'full_name',full_name,
    'normalized_name',normalized_name,'birth_date',birth_date,'admission_date',admission_date,
    'category',category,'qp_mec',qp_mec,'cargo',cargo,'function_label',function_label,
    'raw_lotacao',raw_lotacao,'employment_link',employment_link,'no_analitico',no_analitico,
    'cpf_hmac',resolved_cpf_hmac,'cpf_status',cpf_status,'person_id',person_id,
    'permuted',permuted,'permuta_with',permuta_with,'permuta_location',permuta_location,'permuta_since',permuta_since
  ) ORDER BY row_no)::text,'[]'),'UTF8'),'sha256'),'hex')
  INTO v_fingerprint
  FROM pg_temp.dp_staff_rows_stage;

  SELECT jsonb_build_object(
    'rows_total',v_total,
    'cpf_valid_rows',v_valid,
    'cpf_missing_rows',v_missing,
    'cpf_invalid_rows',v_invalid,
    'cpf_auto_corrected_rows',v_corrected,
    'repeated_cpf_groups',v_repeated_groups,
    'repeated_cpf_rows',v_repeated_rows,
    'harmless_name_variant_groups',v_name_variant_groups,
    'name_conflict_groups',v_name_conflict_groups,
    'new_people',v_new_people,
    'reused_people',v_reused_people,
    'validation_rows',v_validation_rows
  ) INTO v_summary;

  SELECT * INTO v_existing
  FROM public.dp_staff_import_batches
  WHERE id = _batch_id;

  IF FOUND THEN
    IF v_existing.payload_fingerprint <> v_fingerprint THEN
      RAISE EXCEPTION 'dp-import:batch-payload-changed';
    END IF;
    RETURN v_existing.summary;
  END IF;

  INSERT INTO public.dp_staff_import_batches(
    id, reference_date, imported_by, operator_person, operator_engagement,
    payload_fingerprint, summary
  ) VALUES (
    _batch_id, _reference_date, auth.uid(), v_person, v_engagement,
    v_fingerprint, v_summary
  );

  INSERT INTO public.dp_staff_import_rows(
    batch_id,row_no,registration_raw,registration_norm,full_name,normalized_name,
    category,qp_mec,cargo,function_label,raw_lotacao,employment_link,no_analitico,
    admission_date,birth_date,permuted,permuta_with,permuta_location,permuta_since,
    cpf_hmac,person_id,cpf_status,validation_reason,validation_details
  )
  SELECT
    _batch_id,row_no,registration_raw,registration_norm,full_name,normalized_name,
    category,qp_mec,cargo,function_label,raw_lotacao,employment_link,no_analitico,
    admission_date,birth_date,permuted,permuta_with,permuta_location,permuta_since,
    resolved_cpf_hmac,person_id,cpf_status,validation_reason,validation_details
  FROM pg_temp.dp_staff_rows_stage
  ORDER BY row_no;

  RETURN v_summary;
END
$function$;

CREATE OR REPLACE FUNCTION public.dp_staff_import_batch_summary(_batch_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_summary jsonb;
  v_rows jsonb;
BEGIN
  PERFORM public.import_grant();
  SELECT b.summary INTO v_summary
  FROM public.dp_staff_import_batches b
  WHERE b.id = _batch_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'row_no',r.row_no,
    'registration',r.registration_raw,
    'name',r.full_name,
    'cpf_status',r.cpf_status,
    'reason',r.validation_reason,
    'details',r.validation_details
  ) ORDER BY r.row_no),'[]'::jsonb)
  INTO v_rows
  FROM public.dp_staff_import_rows r
  WHERE r.batch_id = _batch_id AND r.validation_reason IS NOT NULL;

  RETURN jsonb_build_object('summary',v_summary,'validation_rows',v_rows);
END
$function$;

REVOKE ALL ON FUNCTION public.normalize_dp_staff_registration(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.normalize_dp_staff_name(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.admin_import_dp_staff_snapshot(uuid,date,jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.dp_staff_import_batch_summary(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_import_dp_staff_snapshot(uuid,date,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dp_staff_import_batch_summary(uuid) TO authenticated;

COMMIT;
