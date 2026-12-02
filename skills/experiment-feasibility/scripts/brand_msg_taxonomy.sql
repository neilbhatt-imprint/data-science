-- Brand + message-taxonomy resolution for Braze campaigns & canvases.
-- Reusable CTE block: exposes MSG_DIM(prog_type, prog_id, name, brand_code, msg_category, ...)
--
-- =====================================================================================
-- VENDORED COPY. Taken from ~/work/sql/_brand.sql on 2026-11-06 so this skill carries
-- the taxonomy rather than pointing at a path only one machine can read. Upstream
-- remains the source of truth for general brand work; re-sync deliberately.
--
-- ONE CORRECTION APPLIED HERE AND NOT YET UPSTREAM: the original reads only the v1
-- Braze schema. CBH and other partly-migrated programs now run canvases in BRAZE_V2,
-- and a v1-only read leaves those UNMAPPED on both brand_code and msg_category. The
-- four source CTEs below union v1 and v2. The two feeds are disjoint on program ID, so
-- the union adds rather than double-counts. See references/braze-sources.md.
--
-- Use this for msg_category. Do NOT reimplement the regex set: it carries carve-outs
-- that an inline rewrite drops. CLD (credit-line DECREASE, an adverse-action notice)
-- routes to COMPLIANCE while CLI (increase) stays in CREDIT_LINE, and EOPI routes to
-- COMPLIANCE despite reading as promotional. An inline version that omitted the CLD
-- carve-out returned a 44.9% unsubscribe rate on CREDIT_LINE -- adverse-action mail
-- misfiled as a growth intervention.
--
-- Name is the right signal for CATEGORY and the wrong one for BRAND. Resolve brand
-- through the account join instead (271 CBH canvases found that way against 12 by name).
-- =====================================================================================
--
-- NOTE: Snowflake RLIKE/REGEXP_LIKE are implicitly FULL-STRING anchored, so every
-- substring test below uses REGEXP_INSTR(...) > 0, which is unanchored.
with canvas_latest as (
    select ID as prog_id, NAME as name, CREATED_AT, FIRST_ENTRY as first_activity, LAST_ENTRY as last_activity,
           ARCHIVED, ENABLED, DRAFT,
           row_number() over (partition by ID order by UPDATED_AT desc) as rn
    from (
        select ID, NAME, CREATED_AT, FIRST_ENTRY, LAST_ENTRY, ARCHIVED, ENABLED, DRAFT,
               UPDATED_AT, _FIVETRAN_DELETED
        from CONSUMER_PRD.BRAZE.CANVAS
        union all
        select ID, NAME, CREATED_AT, FIRST_ENTRY, LAST_ENTRY, ARCHIVED, ENABLED, DRAFT,
               UPDATED_AT, _FIVETRAN_DELETED
        from CONSUMER_PRD.BRAZE_V2.CANVAS
    )
    where coalesce(_FIVETRAN_DELETED, false) = false
),
campaign_latest as (
    select ID as prog_id, NAME as name, CREATED_AT,
           try_to_timestamp_tz(FIRST_SENT) as first_activity,
           try_to_timestamp_tz(LAST_SENT)  as last_activity,
           ARCHIVED, ENABLED, DRAFT,
           row_number() over (partition by ID order by UPDATED_AT desc) as rn
    from (
        select ID, NAME, CREATED_AT, FIRST_SENT, LAST_SENT, ARCHIVED, ENABLED, DRAFT,
               UPDATED_AT, _FIVETRAN_DELETED
        from CONSUMER_PRD.BRAZE.CAMPAIGN
        union all
        select ID, NAME, CREATED_AT, FIRST_SENT, LAST_SENT, ARCHIVED, ENABLED, DRAFT,
               UPDATED_AT, _FIVETRAN_DELETED
        from CONSUMER_PRD.BRAZE_V2.CAMPAIGN
    )
    where coalesce(_FIVETRAN_DELETED, false) = false
),
prog as (
    select 'canvas' as prog_type, prog_id, name, CREATED_AT, first_activity, last_activity, ARCHIVED, ENABLED, DRAFT
    from canvas_latest where rn = 1
    union all
    select 'campaign' as prog_type, prog_id, name, CREATED_AT, first_activity, last_activity, ARCHIVED, ENABLED, DRAFT
    from campaign_latest where rn = 1
),
-- tag-based brand signal. NOTE: tags are the LOWER-trust signal and are used only as a
-- fallback. Braze tags are frequently inherited when a marketer duplicates a canvas, so
-- they go stale ("EB ValentinesDay 021225" carries an HEB tag). Adjudicated against the
-- recipient's actual merchant brand on the 379,132 sends where the two signals disagree,
-- the program NAME is right 63.5% of the time and the TAG only 36.5%. Hence name-first.
tag_brand as (
    select CANVAS_ID as prog_id, 'canvas' as prog_type, upper(TAG) as tag from CONSUMER_PRD.BRAZE.CANVAS_TAG
    union all
    select CAMPAIGN_ID as prog_id, 'campaign' as prog_type, upper(TAG) as tag from CONSUMER_PRD.BRAZE.CAMPAIGN_TAG
    union all
    -- v2 raw carries CANVAS_TAG and CAMPAIGN_TAG even though the dbt staging layer has
    -- not modelled CAMPAIGN_TAG yet, so read the raw schema here.
    select CANVAS_ID as prog_id, 'canvas' as prog_type, upper(TAG) as tag from CONSUMER_PRD.BRAZE_V2.CANVAS_TAG
    union all
    select CAMPAIGN_ID as prog_id, 'campaign' as prog_type, upper(TAG) as tag from CONSUMER_PRD.BRAZE_V2.CAMPAIGN_TAG
),
tag_resolved as (
    select prog_type, prog_id,
           array_agg(distinct case
               when tag in ('HEB') then 'HEB'
               when tag in ('CBH','CRATE','CRATE & BARREL') then 'CBH'
               when tag in ('CB2') then 'CB2'
               when tag in ('SHEL','SHELL') then 'SHEL'
               when tag in ('BB','BB EMOB','BB CONVERSION','BROOKS BROTHERS') then 'BB'
               when tag in ('BOOK','BOOKING') then 'BOOK'
               when tag in ('FTCH','FETCH') then 'FTCH'
               when tag in ('RAK','RAKUTEN') then 'RAK'
               when tag in ('WGR','WESTGATE') then 'WGR'
               when tag in ('THY','TA','TURKISH','TURKISH AIRLINES') then 'THY'
               when tag in ('HICV','HOLIDAY INN CLUB') then 'HICV'
               when tag in ('EB','EB EMOB','EDDIE BAUER') then 'EB'
               when tag in ('CM','CENTRAL MARKET') then 'CM'
               when tag in ('HH','HORIZON HOBBY') then 'HH'
               when tag in ('FANS','FANATICS') then 'FANS'
               when tag in ('APHN','AAN','ALPHAEON') then 'APHN'
               -- KROG added 2026-09-28. No Braze tag mentions Kroger today; the arm exists so
               -- that the day one appears it resolves to a brand instead of UNMAPPED.
               when tag in ('KROG','KROGER') then 'KROG'
           end) as tag_brands
    from tag_brand
    group by 1,2
),
-- name-based brand signal: word-boundary regex over the program name
name_brand as (
    select prog_type, prog_id,
           array_construct_compact(
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(HEB|H-E-B)([^A-Z0-9]|$)')      > 0, 'HEB',  null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(CBH|CRATE|CRATEANDBARREL)([^A-Z0-9]|$)') > 0, 'CBH', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(CB2)([^A-Z0-9]|$)')            > 0, 'CB2',  null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(SHEL|SHELL)([^A-Z0-9]|$)')     > 0, 'SHEL', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(BB|BBCONV|BROOKS)([^A-Z0-9]|$)') > 0, 'BB', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(BOOK|BOOKING)([^A-Z0-9]|$)')   > 0, 'BOOK', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(FTCH|FETCH)([^A-Z0-9]|$)')     > 0, 'FTCH', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(RAK|RAKUTEN)([^A-Z0-9]|$)')    > 0, 'RAK',  null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(WGR|WESTGATE)([^A-Z0-9]|$)')   > 0, 'WGR',  null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(THY|TURKISH|TURKISHAIRLINES)([^A-Z0-9]|$)') > 0, 'THY', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(HICV|HOLIDAYINNCLUB)([^A-Z0-9]|$)') > 0, 'HICV', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(EB|EDDIEBAUER)([^A-Z0-9]|$)')  > 0, 'EB',   null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(CM|CENTRALMARKET)([^A-Z0-9]|$)') > 0, 'CM', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(HH|HORIZONHOBBY)([^A-Z0-9]|$)') > 0, 'HH',  null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(FANS|FANATICS)([^A-Z0-9]|$)')  > 0, 'FANS', null),
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(APHN|AAN|ALPHAEON)([^A-Z0-9]|$)') > 0, 'APHN', null),
             -- KROGER before KROG so leftmost-longest is unambiguous under either engine.
             -- Matches 'Kroger_EMOB_Entry_Tracker', 'kroger-EMOB-Day4-PN', 'Kroger - App Upgrade Reminder'.
             iff(regexp_instr(upper(name), '(^|[^A-Z0-9])(KROGER|KROG)([^A-Z0-9]|$)')      > 0, 'KROG', null)
           ) as name_brands
    from prog
),
msg_dim as (
    select
        p.prog_type,
        p.prog_id,
        p.name,
        p.CREATED_AT,
        p.first_activity,
        p.last_activity,
        p.ARCHIVED,
        p.ENABLED,
        p.DRAFT,
        coalesce(array_size(t.tag_brands), 0) as tag_hits,
        array_size(n.name_brands)             as name_hits,
        -- resolution precedence: single-brand NAME > single-brand tag > MULTI > UNMAPPED
        -- (name before tag: validated 63.5% vs 36.5% against recipient brand -- see above)
        case
            when array_size(n.name_brands) = 1            then n.name_brands[0]::string
            when coalesce(array_size(t.tag_brands),0) = 1 then t.tag_brands[0]::string
            when array_size(n.name_brands) > 1 or coalesce(array_size(t.tag_brands),0) > 1 then 'MULTI'
            else 'UNMAPPED'
        end as brand_code,
        case
            when array_size(n.name_brands) = 1            then 'name'
            when coalesce(array_size(t.tag_brands),0) = 1 then 'tag'
            when array_size(n.name_brands) > 1 or coalesce(array_size(t.tag_brands),0) > 1 then 'multi'
            else 'none'
        end as brand_source,
        -- message taxonomy, evaluated in priority order
        case
            when regexp_instr(upper(p.name), '(^|[^A-Z0-9])(TEST|TESTING|DNU|DUMMY|DEMO)([^A-Z0-9]|$)') > 0
                 or upper(p.name) like 'COPY OF%' or upper(p.name) like 'INC-%' or upper(p.name) like 'INC %'
                 then 'TEST_INTERNAL'
            when regexp_instr(upper(p.name), '(EMOB|ONBOARD)') > 0 then 'ONBOARDING'
            when regexp_instr(upper(p.name), 'STATEMENT') > 0 then 'TXN_STATEMENT'
            when regexp_instr(upper(p.name), '(AUTOPAY|PAYMENT|PAST DUE|PASTDUE|DELINQ|BILL)') > 0 then 'TXN_PAYMENT'
            -- COMPLIANCE also absorbs two families that read as marketing from their names
            -- but are regulatory notices, and which otherwise win the "best marketing copy"
            -- leaderboards on high opens with ~0% CTOR:
            --   EOPI = end-of-promotional-interest / statement-terms change notice
            --          ("Update to Account Statements") -- NOT a promotion despite the regex.
            --   CLD  = credit line DECREASE, an adverse-action notice. CLI (increase) is a
            --          genuine growth intervention and stays in CREDIT_LINE below.
            when regexp_instr(upper(p.name), '(PRIVACY|NOTICE|TERMS|LEGAL|SECURITY|REMEDIATION|COMPLIANCE|EOPI)') > 0
                 or regexp_instr(upper(p.name), '(^|[^A-Z0-9])CLD([^A-Z0-9]|$)') > 0
                 or regexp_instr(upper(p.name), 'CREDIT LINE DECREASE') > 0
                 then 'COMPLIANCE'
            when regexp_instr(upper(p.name), '(PHYSICAL CARD|CARD COMING|CARD SHIPPED|VIRTUAL CARD|PIN)') > 0 then 'CARD_SERVICING'
            when regexp_instr(upper(p.name), '(CONVERSION|CONVERT|ACCEPT OFFER)') > 0
                 or regexp_instr(upper(p.name), '(^|[^A-Z0-9])AO([^A-Z0-9]|$)') > 0 then 'CONVERSION'
            when regexp_instr(upper(p.name), '(^|[^A-Z0-9])CLI([^A-Z0-9]|$)') > 0
                 or regexp_instr(upper(p.name), 'CREDIT LINE') > 0 then 'CREDIT_LINE'
            when regexp_instr(upper(p.name), '(OFFER|REWARD|2X|3X|LTO|SALE|DISCOUNT|BOGO|PROMO|CASH BACK)') > 0 then 'PROMOTIONAL'
            when regexp_instr(upper(p.name), '(ENGAGEMENT|ENG SERIES|NURTURE|REENGAGE|RE-ENGAGE|VALUEPROP|VALUE PROP)') > 0 then 'ENGAGEMENT'
            when regexp_instr(upper(p.name), '(SURVEY|NPS)') > 0 then 'SURVEY'
            else 'OTHER'
        end as msg_category
    from prog p
    left join tag_resolved t on t.prog_id = p.prog_id and t.prog_type = p.prog_type
    left join name_brand   n on n.prog_id = p.prog_id and n.prog_type = p.prog_type
),
-- Recipient-level brand, used as the fallback when a program is portfolio-wide
-- (UNMAPPED) or spans brands (MULTI). 98.3% of consumers hold exactly one brand.
prod_acct as (
    select PRODUCT_ACCOUNT_UUID,
           max(case when FIELD_NAME = 'consumer_uuid'       then FIELD_VALUE end) as consumer_uuid,
           max(case when FIELD_NAME = 'merchant_shortname'  then FIELD_VALUE end) as shortname
    from EDW_PRD.BRAZE_FEEDER.BRAZE_FEEDER__DIM_PRODUCT_ACCOUNTS
    where FIELD_NAME in ('consumer_uuid', 'merchant_shortname')
    group by 1
),
-- Braze has TWO external-ID spaces and they are not interchangeable:
--   inbound engagement (CONSUMER_PRD.BRAZE.*_EVENT.EXTERNAL_USER_ID) = consumer_uuid
--       verified 1,331,655 matched vs 0 for product_account_uuid, every month 2025-01..2026-09
--   outbound CDI (EDW_PRD.BRAZE_INTEGRATION.BRAZE__*_STORE.EXTERNAL_ID) = product_account_uuid
--       per the Braze 2.0 architecture decision log and the feeder SQL
-- Resolving only consumer_uuid meant any event keyed on the outbound ID silently fell to
-- 'Unknown' with no error. Both arms are unioned here with a key_kind so callers can tell
-- which space a row came from. The two ID namespaces are disjoint, so external_user_id
-- remains unique across the union and every existing join stays 1:1.
acct_key as (
    select consumer_uuid       as external_user_id, 'consumer'        as key_kind, shortname from prod_acct
    where consumer_uuid is not null and shortname is not null
    union all
    select PRODUCT_ACCOUNT_UUID as external_user_id, 'product_account' as key_kind, shortname from prod_acct
    where PRODUCT_ACCOUNT_UUID is not null and shortname is not null
),
user_brand as (
    select external_user_id,
           min(key_kind) as key_kind,
           iff(count(distinct shortname) = 1,
               -- normalise feeder shortname onto the program brand_code vocabulary
               case max(shortname) when 'TA' then 'THY' else max(shortname) end,
               'MULTI_BRAND_USER') as user_brand_code,
           count(distinct shortname) as user_brand_count
    from acct_key
    group by 1
),
-- MERCHANT_SHORTNAME='KROG' is an umbrella over 19 Kroger banners. Kroger's own marketing is
-- organised by banner, so a targeting cut that treats "Kroger" as one brand is less useful to
-- them than one naming Fred Meyer, King Soopers and Ralphs separately. BRAZE__EVENT_STORE
-- carries the banner-level MERCHANT_KEY; the banner sum reconciles to the KROG account total.
-- Harris Teeter runs a SEPARATE FISCAL CALENDAR (FY2026 starts 2026-01-28, not 2026-02-01),
-- so any period-over-period cut must exclude HT or handle its calendar explicitly -- hence
-- the is_harris_teeter flag rather than a silent roll-up.
krog_banner as (
    select EXTERNAL_ID   as product_account_uuid,
           MERCHANT_KEY  as banner_key,
           case MERCHANT_KEY
               when 'kroger'             then 'Kroger'
               when 'fredmeyer'          then 'Fred Meyer'
               when 'kingsoopers'        then 'King Soopers'
               when 'ralphs'             then 'Ralphs'
               -- Apostrophes are DOUBLED, not double-quoted: in Snowflake a double-quoted
               -- string is an IDENTIFIER, so "Fry's Food" is an unknown-column error.
               when 'frysfood'           then 'Fry''s Food'
               when 'smithsfoodanddrug'  then 'Smith''s Food & Drug'
               when 'smiths'             then 'Smith''s'
               when 'dillons'            then 'Dillons'
               when 'picknsave'          then 'Pick n Save'
               when 'citymarket'         then 'City Market'
               when 'marianos'           then 'Mariano''s'
               when 'payless'            then 'Payless'
               when 'metromarket'        then 'Metro Market'
               when 'bakersplus'         then 'Baker''s Plus'
               when 'jaycfoods'          then 'JayC Foods'
               when 'qfc'                then 'QFC'
               when 'gerbes'             then 'Gerbes'
               when 'food4less'          then 'Food 4 Less'
               when 'harristeeter'       then 'Harris Teeter'
               else initcap(MERCHANT_KEY)
           end as banner_name,
           MERCHANT_KEY = 'harristeeter' as is_harris_teeter
    from EDW_PRD.BRAZE_INTEGRATION.BRAZE__EVENT_STORE
    where EXTERNAL_ID in (
        select distinct PRODUCT_ACCOUNT_UUID
        from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS
        where MERCHANT_SHORTNAME = 'KROG' and PRODUCT_ACCOUNT_UUID is not null
    )
    qualify row_number() over (partition by EXTERNAL_ID order by EVENT_TIME desc) = 1
)
