# Company Salary Benchmark by Job Role and Country (SQL)

A SQL project that shows job seekers **which companies pay below, within, or above the market rate** for a given job role in a given country.

---

## Project Overview

Salary ranges vary a lot between countries and between companies. A raw salary number doesn't tell you whether an offer is good. This project compares each company's median salary for a role against the **typical salary range for that role in the same country**, and labels the company accordingly.

**Who is this for?** Job seekers who want to decide which companies to target for a specific role and country.

## Business Questions Answered

1. What is the typical (median) salary range for each job role in each country?
2. Which companies pay **above**, **within**, or **below** that range?
3. How far is a company's median salary from the country median?
4. How reliable is each result (how many postings is it based on)?

## Tools and Skills Used

- **SQL (PostgreSQL)**
- Common Table Expressions (CTEs)
- Window/aggregate percentile functions: `PERCENTILE_CONT`
- Multi-table joins: `INNER JOIN`, `CROSS JOIN`
- `CASE` logic for categorisation
- Optional filtering using a settings CTE (`NULL`-based filter pattern)

## Statistical Salary Analysis Pipeline

This project employs a robust statistical workflow to clean, analyze, and infer Data Analyst population salaries using SQL.

### 1. Key Statistical Formulas & PostgreSQL Implementation

| Metric / Concept | Mathematical Formula | PostgreSQL Syntax | Purpose |
| :--- | :--- | :--- | :--- |
| **Sample Mean ($\bar{x}$)** | $\bar{x} = \frac{\sum x_i}{n}$ | `AVG(salary_year_avg)` | Measures overall central tendency (sensitive to extreme outliers). |
| **Median ($50^{\text{th}}$ Percentile)** | $P_{50}$ | `PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY salary_year_avg)` | Measures true typical salary in skewed distributions. |
| **$25^{\text{th}}$ Percentile ($Q1$)** | $P_{25}$ | `PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY salary_year_avg)` | Lower boundary of middle 50% salary market. |
| **$75^{\text{th}}$ Percentile ($Q3$)** | $P_{75}$ | `PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY salary_year_avg)` | Upper boundary of middle 50% salary market. |
| **Interquartile Range (IQR)** | $\text{IQR} = Q3 - Q1$ | `Q3 - Q1` | Measures spread of middle 50% of data; resistant to outliers. |
| **Sample Standard Deviation ($s$)** | $s = \sqrt{\frac{\sum (x_i - \bar{x})^2}{n - 1}}$ | `STDDEV_SAMP(salary_year_avg)` | Quantifies dispersion around the mean using sample degrees of freedom ($n - 1$). |
| **Standard Error ($SE$)** | $SE = \frac{s}{\sqrt{n}}$ | `STDDEV_SAMP(salary_year_avg) / SQRT(COUNT(*))` | Measures variability of sample mean relative to true population mean. |
| **Margin of Error (95% CI)** | $MoE = 1.96 \times \left(\frac{s}{\sqrt{n}}\right)$ | `1.96 * (STDDEV_SAMP(salary_year_avg) / SQRT(COUNT(*)))` | Precision range around sample mean at 95% confidence level. |

### 2. Outlier Detection Rules (1.5x IQR Rule)

To prevent severe right-skewness from distorting population estimates, extreme values are flagged and filtered using the **1.5x IQR Rule**:

$$\text{Lower Outlier Threshold} = Q1 - (1.5 \times \text{IQR})$$
$$\text{Upper Outlier Threshold} = Q3 + (1.5 \times \text{IQR})$$

### 3. Population Inference (95% Confidence Interval)

Applying the **Central Limit Theorem ($n \ge 30$)**, the 95% Confidence Interval for the true population mean salary is calculated on the cleaned dataset as:

$$\text{95\% CI} = \bar{x}_{\text{clean}} \pm \left(1.96 \times \frac{s_{\text{clean}}}{\sqrt{n}}\right)$$

```sql
-- PostgreSQL Syntax for 95% Confidence Interval Limits
SELECT 
    AVG(salary_year_avg) - (1.96 * (STDDEV_SAMP(salary_year_avg) / SQRT(COUNT(*)))) AS ci_lower_95,
    AVG(salary_year_avg) + (1.96 * (STDDEV_SAMP(salary_year_avg) / SQRT(COUNT(*)))) AS ci_upper_95
FROM cleaned_salaries;
```

## Dataset

Job postings data with the following tables used:

| Table | Purpose |
|---|---|
| `job_postings_fact` | Job postings, including country, job title and yearly average salary |
| `company_dim` | Company names, joined on `company_id` |

Only postings with a non-null `salary_year_avg` are used.


## Approach

The query is built in three steps:

| Step | CTE | What it does |
|---|---|---|
| 0 | `filters` | A settings panel: filter by country, job title, and minimum postings per company |
| 1 | `country_role_stats` | Calculates the market benchmark for each country and role: Q1 (25th percentile), median, Q3 (75th percentile), IQR, and number of postings |
| 2 | `company_role_salary` | Calculates each company's median salary and posting count per country and role |
| 3 | Final `SELECT` | Joins the two, compares each company to its country benchmark, and labels it |

### Categorisation Logic

| Condition | Label |
|---|---|
| Company median < country Q1 | **Lower Than Country Standard** |
| Company median > country Q3 | **Higher Than Country Standard** |
| Otherwise | **Country Standard** |

### Why quartiles and medians instead of averages?

Salary data is often skewed by a few very high or very low values. Medians and quartiles are far less affected by outliers than means, so they give a fairer picture of the "typical" range.

### Handling small samples

A company with one or two postings can look extremely high or low by chance. Instead of dropping these rows (which could remove small countries entirely), the query:

- shows how many postings each company result is based on, and
- adds a `sample_size_flag` column (`Low sample` when fewer than 3 postings).

A `min_jobs` setting is also available if you want to hide thin data.

## How to Use

1. Open the query file in your SQL client (connected to the database above).
2. Edit only the `filters` block at the top:

```sql
WITH filters AS (
    SELECT
        'India'        AS f_country,   -- or NULL for all countries
        'Data Analyst' AS f_title,     -- or NULL for all roles
        1              AS min_jobs     -- minimum postings per company
),
```

3. Run the query.

## Output Columns

| Column | Meaning |
|---|---|
| `country` | Country of the job posting |
| `company_name` | Company |
| `job_title` | Job role |
| `median_salary` | Company's median yearly salary for the role |
| `diff_from_country_median` | Difference from the country median (+ above, - below) |
| `salary_category` | Lower / Within / Higher than country standard |
| `sample_size_flag` | `OK` or `Low sample` |

Additional columns (company posting count, country median, Q1, Q3, IQR) are included in the query as commented-out lines for deeper analysis.


## Limitations

- Salaries come from job postings that publish a salary, which may not represent all postings.
- Companies with few postings have less reliable medians (flagged in the output).
- The country benchmark includes the postings of the company being compared.
- Postings without a matching company record are excluded from the company-level step.
- Salary currency is assumed to be consistent across the dataset; verify this before comparing countries directly.

## Future Improvements

- Rank companies within each country and role using `RANK() OVER (PARTITION BY ...)`
- Add skills analysis: which skills are linked to above-market pay?
- Visualise results in Power BI, Tableau, or Python (pandas + matplotlib)
- Add a time dimension to see salary trends by posting date

## Repository Structure

```
├── README.md
├──1_sql_files/
│             ├── salary_benchmark.sql     # main query
│             └── result_data.csv  # Query Result.
├── images/
│        ├── median_salary_by_role.png
│        └── median_salary.png
│
└──.gitignore
```
