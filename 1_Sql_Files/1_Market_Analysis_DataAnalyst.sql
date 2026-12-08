/*
============================================================================================

        PROJECT : Company Salary vs. Country Salary Benchmark (by Job Role)
        GOAL    : Identify whether companies pay below, within, or above the market 
                  average for a given job role and country, helping job seekers target 
                  higher-paying employers.

        Target Country : India 
        Target Role Pattern : Data Analyst (includes Senior, Associate, Lead, etc.)

        QUESTION: As a job seeker, which companies should I target to land a job with 
                  a higher salary?

        METHODOLOGY:
            1. Calculate the mean average salary for each job role by country.
            2. Compare individual company salaries against the country's mean salary 
               to categorize compensation (Below, Within, or Above Market Range).
            3. Generate actionable insights on top-paying companies for job seekers.

        QUERY FLOW:
            filters -> country_role_stats -> company_role_salary -> final SELECT
            (Joins the CTEs and applies target filters)

        USAGE   : Edit parameters inside the 'filters' CTE, then run the script.
        
============================================================================================
*/


-- STEP 0: SETTINGS PANEL (one row; the final WHERE clause reads these)
WITH filters AS (
    SELECT
        'India' AS f_country,       -- 'India' to filter; NULL::text = all countries
        'Data Analyst' AS f_title,    -- Substring to filter (catches Senior Data Analyst, Associate Data Analyst, etc.)
        1      AS min_jobs     -- min postings per company; 1 = hide nothing
),


-- STEP 1: COUNTRY BENCHMARK
-- For each country + role, use ALL postings with a salary to find the
-- "normal" market range: q1 (25th pct), median, q3 (75th pct), iqr, job_count.
country_role_stats AS (
    SELECT 
        job_country, 
        job_title_short, 
        COUNT(job_id) AS job_count, 

        PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY salary_year_avg) AS q1,
        PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY salary_year_avg) AS median_salary,
        PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY salary_year_avg) AS q3,

        PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY salary_year_avg)
        - PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY salary_year_avg) AS iqr

    FROM job_postings_fact
    WHERE salary_year_avg IS NOT NULL
    GROUP BY job_country, job_title_short
),


-- STEP 2: COMPANY SALARY
-- For each country + company + role: the company's median salary and
-- how many postings it is based on.
company_role_salary AS (
    SELECT 
        job.job_country,
        job.company_id,
        comp.name AS company_name,
        job.job_title_short AS job_title,
        COUNT(job.job_id) AS company_job_count,
        PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY job.salary_year_avg) AS median_salary

    FROM job_postings_fact AS job
    INNER JOIN company_dim AS comp 
        ON job.company_id = comp.company_id
    WHERE job.salary_year_avg IS NOT NULL
    GROUP BY job.job_country, job.company_id, comp.name, job.job_title_short
)


-- STEP 3: FINAL RESULT (user-friendly view)
SELECT 
    -- ---- Shown by default ----
    c.job_country AS country,
    c.company_name,
    c.job_title,
    ROUND(c.median_salary::numeric, 2) AS median_salary,        -- company's median salary

    -- How far the company is from the country median (+ above, - below)
    ROUND((c.median_salary - s.median_salary)::numeric, 2)
        AS diff_from_country_median,

    -- Where the company sits in the country range
    CASE
        WHEN c.median_salary < s.q1 THEN 'Lower Than Country Standard'   -- below 25th pct
        WHEN c.median_salary > s.q3 THEN 'Higher Than Country Standard'  -- above 75th pct
        ELSE 'Country Standard'                                         -- in between
    END AS salary_category,

    -- Trust label: companies with very few postings are unreliable
    CASE
        WHEN c.company_job_count < 3 THEN 'Low sample'
        ELSE 'OK'
    END AS sample_size_flag

    -- ---- Hidden for now (uncomment for deeper analysis) ----
    -- NOTE: to use any of these, add a comma after 'sample_size_flag' above.
    -- , c.company_job_count AS company_job_count                     -- postings behind company median
    -- , s.job_count AS country_role_job_count                        -- postings behind country benchmark
    -- , ROUND(s.median_salary::numeric, 2) AS country_median_salary  -- country median
    -- , ROUND(s.q1::numeric, 2) AS country_q1                        -- country low-end benchmark
    -- , ROUND(s.q3::numeric, 2) AS country_q3                        -- country high-end benchmark
    -- , ROUND(s.iqr::numeric, 2) AS country_iqr 
    
FROM company_role_salary AS c

-- Match each company row to its country + role benchmark
INNER JOIN country_role_stats AS s 
    ON c.job_country = s.job_country 
    AND c.job_title  = s.job_title_short

-- Copy the single settings row onto every result row so WHERE can use it
CROSS JOIN filters AS f

-- FILTERS: Updated to use ILIKE for partial/substring matching
WHERE (f.f_country IS NULL OR c.job_country = f.f_country)
  AND (f.f_title   IS NULL OR c.job_title   ILIKE '%' || f.f_title || '%')
  AND c.company_job_count >= f.min_jobs

-- Group by country, highest-paying companies first
ORDER BY 
    c.job_country,
    c.median_salary - s.median_salary DESC;