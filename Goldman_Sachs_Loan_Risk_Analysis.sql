-- =====================================================
-- GOLDMAN SACHS: LOAN RISK ANALYSIS
-- Database: goldman_sachs
-- Source loan records: 270,299
-- Successfully imported: 265,248
-- Records not imported: 5,051
-- Note: Analysis is based on the 265,248 successfully imported records.
-- Tool: MySQL Workbench
-- =====================================================

-- =====================================================
-- DATA CLEANING AND PREPARATION
-- =====================================================
-- 1. Created a backup of the original loan table.
-- 2. Added PRIMARY KEY on loan_id.
-- 3. Converted issue_d from TEXT to DATE format.
-- 4. Converted issue_year from DOUBLE to INT.
-- 5. Standardised term values into numeric months (36, 60).
-- 6. Standardised loan type categories:
--    Individual, Joint, Direct Pay, Joint App.
-- 7. Checked missing values in key loan fields.
-- 8. Verified loan_id uniqueness and non-null values.
-- 9. Verified loan-to-customer matching.
--
-- Final cleaned loan records: 265,248
-- =====================================================
USE goldman_sachs;
CREATE TABLE loan_backup_before_cleaning AS
SELECT *
FROM loan;
SET SQL_SAFE_UPDATES = 0;
SELECT COLUMN_NAME, DATA_TYPE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'goldman_sachs'
AND TABLE_NAME = 'loan';
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT loan_id) AS unique_loan_ids,
    SUM(loan_id IS NULL) AS null_loan_ids
FROM loan;
ALTER TABLE loan
ADD PRIMARY KEY (loan_id);
UPDATE loan
SET issue_d = CONCAT(
    CASE SUBSTRING_INDEX(issue_d, '-', 1)
        WHEN 'Jan' THEN '01'
        WHEN 'Feb' THEN '02'
        WHEN 'Mar' THEN '03'
        WHEN 'Apr' THEN '04'
        WHEN 'May' THEN '05'
        WHEN 'Jun' THEN '06'
        WHEN 'Jul' THEN '07'
        WHEN 'Aug' THEN '08'
        WHEN 'Sep' THEN '09'
        WHEN 'Oct' THEN '10'
        WHEN 'Nov' THEN '11'
        WHEN 'Dec' THEN '12'
    END,
    '-01-',
    CASE
        WHEN CAST(SUBSTRING_INDEX(issue_d, '-', -1) AS UNSIGNED) <= 26
        THEN CONCAT('20', SUBSTRING_INDEX(issue_d, '-', -1))
        ELSE CONCAT('19', SUBSTRING_INDEX(issue_d, '-', -1))
    END
)
WHERE loan_id IS NOT NULL;
ALTER TABLE loan
MODIFY COLUMN issue_d DATE;
ALTER TABLE loan
MODIFY COLUMN issue_year INT;
UPDATE loan
SET term = CAST(
    TRIM(REPLACE(term, 'months', '')) AS UNSIGNED
)
WHERE loan_id IS NOT NULL;
ALTER TABLE loan
MODIFY COLUMN term INT;
UPDATE loan
SET type = CASE UPPER(TRIM(type))
    WHEN 'INDIVIDUAL' THEN 'Individual'
    WHEN 'JOINT' THEN 'Joint'
    WHEN 'DIRECT_PAY' THEN 'Direct Pay'
    WHEN 'JOINT APP' THEN 'Joint App'
    ELSE TRIM(type)
END
WHERE loan_id IS NOT NULL;
SELECT
    COUNT(*) AS total_rows,
    SUM(issue_d IS NULL) AS null_issue_dates,
    SUM(issue_year IS NULL) AS null_issue_years,
    SUM(term IS NULL) AS null_terms,
    SUM(type IS NULL) AS null_types
FROM loan;
SELECT DISTINCT term
FROM loan
ORDER BY term;
SELECT DISTINCT type
FROM loan
ORDER BY type;
SELECT
    COUNT(*) AS matched_loans,
    COUNT(DISTINCT l.customer_id) AS matched_customers
FROM loan l
INNER JOIN customer c
    ON l.customer_id = c.customer_id;
    -- =====================================================
-- Q1: CUSTOMER DEMOGRAPHICS BY REGION
-- Objective:
-- Analyse regional customer distribution, average
-- annual income, prime/subprime loan shares and
-- rank regions by prime loan share.
-- =====================================================
SELECT COLUMN_NAME
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'goldman_sachs'
AND TABLE_NAME = 'loan';


USE goldman_sachs;
WITH customer_region AS (
    SELECT
	sr.region,
        COUNT(DISTINCT c.customer_id) AS unique_customers,
        ROUND(AVG(c.annual_inc), 2) AS avg_annual_income
    FROM customer c
    JOIN state_region sr
        ON c.addr_state = sr.state
    GROUP BY sr.region
),
loan_region AS (
    SELECT
        sr.region,
        COUNT(l.loan_id) AS total_loans,
SUM(CASE
            WHEN l.grade IN ('A', 'B') THEN 1
            ELSE 0
        END) AS prime_loans,

        SUM(CASE
            WHEN l.grade IN ('E', 'F', 'G') THEN 1
            ELSE 0
        END) AS subprime_loans

    FROM loan l
    JOIN customer c
        ON l.customer_id = c.customer_id
    JOIN state_region sr
        ON c.addr_state = sr.state
    GROUP BY sr.region
)

SELECT
    cr.region,
    cr.unique_customers,
    cr.avg_annual_income,

    ROUND(lr.prime_loans * 100.0 /
        NULLIF(lr.total_loans, 0), 2) AS prime_share_pct,

    ROUND(lr.subprime_loans * 100.0 /
        NULLIF(lr.total_loans, 0), 2) AS subprime_share_pct,

    RANK() OVER (
        ORDER BY lr.prime_loans * 100.0 /
        NULLIF(lr.total_loans, 0) DESC
    ) AS prime_share_rank

FROM customer_region cr
JOIN loan_region lr
    ON cr.region = lr.region

ORDER BY prime_share_rank;
-- =====================================================
-- =====================================================
-- Q2: PORTFOLIO HEALTH ANALYSIS
-- Objective:
-- Analyse loan status distribution, overall bad-loan
-- rate and resolved bad-loan rate.
-- =====================================================
USE goldman_sachs;

SELECT
    loan_status,
    COUNT(*) AS total_loans,

    ROUND(
        COUNT(*) * 100.0 /
        (SELECT COUNT(*) FROM loan),
        2
    ) AS loan_percentage

FROM loan
GROUP BY loan_status
ORDER BY total_loans DESC;

WITH loan_metrics AS (
    SELECT
        COUNT(*) AS total_loans,

        SUM(CASE
            WHEN loan_status IN ('Charged Off', 'Default')
            THEN 1 ELSE 0
        END) AS bad_loans,

        SUM(CASE
            WHEN loan_status IN ('Fully Paid', 'Charged Off')
            THEN 1 ELSE 0
        END) AS resolved_loans,

        SUM(CASE
            WHEN loan_status = 'Charged Off'
            THEN 1 ELSE 0
        END) AS resolved_bad_loans

    FROM loan
)

SELECT
    total_loans,
    bad_loans,

    ROUND(
        bad_loans * 100.0 / total_loans, 2
    ) AS overall_bad_loan_rate,

    resolved_loans,

    ROUND(
        resolved_bad_loans * 100.0 /
        NULLIF(resolved_loans, 0), 2
    ) AS resolved_bad_loan_rate

FROM loan_metrics;
-- =====================================================
-- =====================================================
-- Q3: LOAN RISK CLASSIFICATION
-- Objective:
-- Classify loans into High, Medium and Low risk
-- using loan grade, customer income and loan
-- amount / payment-to-income (PTI) indicators.
-- =====================================================
USE goldman_sachs;

WITH customer_income AS (
    SELECT
        customer_id,
        annual_inc,
        NTILE(5) OVER (ORDER BY annual_inc) AS income_band
    FROM customer
    WHERE annual_inc IS NOT NULL
),
risk_data AS (
    SELECT
        l.loan_id,
        l.loan_status,
        l.funded_amount,
        CASE
            WHEN (
                CASE WHEN l.grade IN ('E','F','G') THEN 1 ELSE 0 END
                + CASE WHEN ci.income_band = 1 THEN 1 ELSE 0 END
                + CASE
                    WHEN l.loan_amount > 20000
                      OR (l.installment * 12.0 /
                          NULLIF(ci.annual_inc, 0)) * 100 > 15
                    THEN 1 ELSE 0
                  END
            ) = 3 THEN 'High'

            WHEN (
                CASE WHEN l.grade IN ('E','F','G') THEN 1 ELSE 0 END
                + CASE WHEN ci.income_band = 1 THEN 1 ELSE 0 END
                + CASE
                    WHEN l.loan_amount > 20000
                      OR (l.installment * 12.0 /
                          NULLIF(ci.annual_inc, 0)) * 100 > 15
                    THEN 1 ELSE 0
                  END
            ) = 2 THEN 'Medium'
            ELSE 'Low'
        END AS risk_flag
    FROM loan l
    JOIN customer_income ci
        ON l.customer_id = ci.customer_id
)
SELECT
    rd.risk_flag,
    COUNT(*) AS loan_count,
    ROUND(SUM(l.funded_amount), 2) AS total_funded_amount,
    ROUND(
        AVG(
            CASE
                WHEN l.loan_status IN ('Charged Off','Default')
                THEN 1.0 ELSE 0.0
            END
        ) * 100, 2
    ) AS bad_loan_rate
FROM risk_data rd
JOIN loan l ON rd.loan_id = l.loan_id
GROUP BY rd.risk_flag
ORDER BY
    CASE rd.risk_flag
        WHEN 'High' THEN 1
        WHEN 'Medium' THEN 2
        WHEN 'Low' THEN 3
    END;
-- =====================================================
-- =====================================================
-- Q4: LOAN PERFORMANCE BY STATE
-- Objective:
-- Identify the five states with the lowest and highest
-- bad-loan rates among states with at least 500 loans.
-- Compare average loan amounts and interest rates to
-- assess whether riskier states are charged more.
-- =====================================================
USE goldman_sachs;

SELECT
    loan_status,
    COUNT(*) AS total_loans
FROM loan
GROUP BY loan_status
ORDER BY total_loans DESC;
USE goldman_sachs;

WITH state_performance AS (
    SELECT
        state,
        COUNT(*) AS total_loans,

        SUM(
            CASE
                WHEN loan_status IN ('Charged Off', 'Default')
                THEN 1 ELSE 0
            END
        ) AS bad_loans,

        ROUND(
            SUM(
                CASE
                    WHEN loan_status IN ('Charged Off', 'Default')
                    THEN 1 ELSE 0
                END
            ) * 100.0 / COUNT(*),
            2
        ) AS bad_loan_rate,

        ROUND(AVG(loan_amount), 2) AS avg_loan_amount,
        ROUND(AVG(int_rate), 2) AS avg_interest_rate

    FROM loan
    WHERE state IS NOT NULL
    GROUP BY state
    HAVING COUNT(*) >= 500
),

ranked_states AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            ORDER BY bad_loan_rate ASC
        ) AS safest_rank,

        ROW_NUMBER() OVER (
            ORDER BY bad_loan_rate DESC
        ) AS riskiest_rank

    FROM state_performance
)

SELECT
    state,
    total_loans,
    bad_loans,
    bad_loan_rate,
    avg_loan_amount,
    avg_interest_rate,

    CASE
        WHEN safest_rank <= 5 THEN 'Safest 5'
        WHEN riskiest_rank <= 5 THEN 'Riskiest 5'
    END AS state_category

FROM ranked_states
WHERE safest_rank <= 5
   OR riskiest_rank <= 5

ORDER BY bad_loan_rate;
-- =====================================================
-- =====================================================
-- Q5: YEARLY LOAN GROWTH ANALYSIS
-- Objective:
-- Analyse annual loan volume and funded amount,
-- calculate year-over-year growth using LAG(),
-- and identify loan purposes with the fastest
-- funded-amount growth between 2015 and 2019.
-- =====================================================
#Part A
USE goldman_sachs;

WITH yearly_loans AS (
    SELECT
        issue_year,
        COUNT(*) AS total_loans,
        SUM(funded_amount) AS total_funded_amount
    FROM loan
    WHERE issue_year IS NOT NULL
    GROUP BY issue_year
),

growth AS (
    SELECT
        issue_year,
        total_loans,
        total_funded_amount,

        LAG(total_loans) OVER (
            ORDER BY issue_year
        ) AS previous_year_loans,

        LAG(total_funded_amount) OVER (
            ORDER BY issue_year
        ) AS previous_year_funded

    FROM yearly_loans
)

SELECT
    issue_year,
    total_loans,
    ROUND(total_funded_amount, 2) AS total_funded_amount,

    ROUND(
        (total_loans - previous_year_loans)
        * 100.0 / NULLIF(previous_year_loans, 0),
        2
    ) AS loan_growth_pct,

    ROUND(
        (total_funded_amount - previous_year_funded)
        * 100.0 / NULLIF(previous_year_funded, 0),
        2
    ) AS funded_amount_growth_pct

FROM growth
ORDER BY issue_year;
#Part B
WITH purpose_growth AS (
    SELECT
        purpose,

        SUM(
            CASE WHEN issue_year = 2015
            THEN funded_amount ELSE 0 END
        ) AS funded_2015,

        SUM(
            CASE WHEN issue_year = 2019
            THEN funded_amount ELSE 0 END
        ) AS funded_2019

    FROM loan
    WHERE issue_year IN (2015, 2019)
    GROUP BY purpose
)

SELECT
    purpose,
    ROUND(funded_2015, 2) AS funded_2015,
    ROUND(funded_2019, 2) AS funded_2019,

    ROUND(
        (funded_2019 - funded_2015)
        * 100.0 / NULLIF(funded_2015, 0),
        2
    ) AS growth_percentage

FROM purpose_growth
WHERE funded_2015 > 0
ORDER BY growth_percentage DESC;
-- =====================================================
-- =====================================================
-- Q6: BORROWER PROFILE AND REPAYMENT ANALYSIS
-- Objective:
-- Analyse repayment performance by home ownership
-- and income verification status.
-- Compare loan count, average loan amount,
-- repayment rate and bad-loan rate.
-- =====================================================
USE goldman_sachs;

SELECT
    c.home_ownership,
    COUNT(l.loan_id) AS total_loans,

    ROUND(AVG(l.loan_amount), 2) AS avg_loan_amount,

    ROUND(
        SUM(
            CASE
                WHEN l.loan_status = 'Fully Paid'
                THEN 1 ELSE 0
            END
        ) * 100.0 / COUNT(l.loan_id),
        2
    ) AS repayment_rate,

    ROUND(
        SUM(
            CASE
                WHEN l.loan_status IN ('Charged Off', 'Default')
                THEN 1 ELSE 0
            END
        ) * 100.0 / COUNT(l.loan_id),
        2
    ) AS bad_loan_rate

FROM loan l
JOIN customer c
    ON l.customer_id = c.customer_id

GROUP BY c.home_ownership
ORDER BY total_loans DESC;
SELECT
    c.verification_status,
    COUNT(l.loan_id) AS total_loans,

    ROUND(AVG(l.loan_amount), 2) AS avg_loan_amount,

    ROUND(
        SUM(
            CASE
                WHEN l.loan_status = 'Fully Paid'
                THEN 1 ELSE 0
            END
        ) * 100.0 / COUNT(l.loan_id),
        2
    ) AS repayment_rate,

    ROUND(
        SUM(
            CASE
                WHEN l.loan_status IN ('Charged Off', 'Default')
                THEN 1 ELSE 0
            END
        ) * 100.0 / COUNT(l.loan_id),
        2
    ) AS bad_loan_rate

FROM loan l
JOIN customer c
    ON l.customer_id = c.customer_id

GROUP BY c.verification_status
ORDER BY bad_loan_rate DESC;
-- =====================================================
-- =====================================================
-- Q7: INTEREST RATE AND RISK ANALYSIS
-- Objective:
-- Calculate average interest rates by loan grade,
-- loan purpose and geographical region.
-- Compare average interest rates with bad-loan rates
-- across grades to assess whether loan pricing
-- increases in line with credit risk.
-- =====================================================
#Part A — Average interest rate by grade
USE goldman_sachs;

SELECT
    grade,
    COUNT(*) AS total_loans,
    ROUND(AVG(int_rate), 2) AS avg_interest_rate
FROM loan
GROUP BY grade
ORDER BY grade;
#Part B — Average interest rate by purpose
SELECT
    purpose,
    COUNT(*) AS total_loans,
    ROUND(AVG(int_rate), 2) AS avg_interest_rate
FROM loan
GROUP BY purpose
ORDER BY avg_interest_rate DESC;
#Part C — Average interest rate by region
SELECT
    sr.region,
    COUNT(l.loan_id) AS total_loans,
    ROUND(AVG(l.int_rate), 2) AS avg_interest_rate
FROM loan l
JOIN customer c
    ON l.customer_id = c.customer_id
JOIN state_region sr
    ON c.addr_state = sr.state
GROUP BY sr.region
ORDER BY avg_interest_rate DESC;

#Part D — Interest rate vs bad-loan rate by grade
SELECT
    grade,
    COUNT(*) AS total_loans,

    ROUND(AVG(int_rate), 2) AS avg_interest_rate,

    SUM(
        CASE
            WHEN loan_status IN ('Charged Off', 'Default')
            THEN 1 ELSE 0
        END
    ) AS bad_loans,

    ROUND(
        SUM(
            CASE
                WHEN loan_status IN ('Charged Off', 'Default')
                THEN 1 ELSE 0
            END
        ) * 100.0 / COUNT(*),
        2
    ) AS bad_loan_rate

FROM loan
GROUP BY grade
ORDER BY grade;
-- =====================================================
-- =====================================================
-- Q8: LOAN PURPOSE TRENDS AND PORTFOLIO RISK
-- Objective:
-- Rank loan purposes by loan volume and total funded
-- amount, calculate bad-loan rates and share of total
-- principal lost, and identify purposes suitable
-- for portfolio growth or tighter lending controls.
-- =====================================================
USE goldman_sachs;

WITH purpose_analysis AS (
    SELECT
        purpose,
        COUNT(*) AS total_loans,
        SUM(funded_amount) AS total_funded_amount,

        SUM(
            CASE
                WHEN loan_status IN ('Charged Off', 'Default')
                THEN 1 ELSE 0
            END
        ) AS bad_loans,

        SUM(
            CASE
                WHEN loan_status IN ('Charged Off', 'Default')
                THEN funded_amount ELSE 0
            END
        ) AS bad_loan_funded_amount

    FROM loan
    GROUP BY purpose
),

purpose_metrics AS (
    SELECT
        *,
        ROUND(
            bad_loans * 100.0 / NULLIF(total_loans, 0),
            2
        ) AS bad_loan_rate,

        ROUND(
            bad_loan_funded_amount * 100.0 /
            NULLIF(SUM(bad_loan_funded_amount) OVER (), 0),
            2
        ) AS share_of_total_principal_lost,

        RANK() OVER (
            ORDER BY total_loans DESC
        ) AS loan_count_rank,

        RANK() OVER (
            ORDER BY total_funded_amount DESC
        ) AS funded_amount_rank

    FROM purpose_analysis
)

SELECT
    purpose,
    total_loans,
    loan_count_rank,
    ROUND(total_funded_amount, 2) AS total_funded_amount,
    funded_amount_rank,
    bad_loans,
    bad_loan_rate,
    ROUND(bad_loan_funded_amount, 2) AS bad_loan_funded_amount,
    share_of_total_principal_lost

FROM purpose_metrics
ORDER BY loan_count_rank;
-- =====================================================
-- =====================================================
-- Q9: INCOME VS DEFAULT RISK ANALYSIS
-- Objective:
-- Segment borrowers into five annual income bands.
-- Analyse loan count, average loan amount, average
-- interest rate, average payment-to-income (PTI)
-- and bad-loan rate across income bands.
-- Assess how repayment risk changes as income rises.
-- =====================================================
USE goldman_sachs;

SELECT
    income_band,
    COUNT(*) AS total_loans,
    ROUND(AVG(loan_amount), 2) AS avg_loan_amount,
    ROUND(AVG(int_rate), 2) AS avg_interest_rate,
    ROUND(AVG(estimated_pti), 2) AS avg_estimated_pti_pct,
    ROUND(
        SUM(CASE
            WHEN loan_status IN ('Charged Off', 'Default')
            THEN 1 ELSE 0
        END) * 100.0 / COUNT(*),
        2
    ) AS bad_loan_rate

FROM (
    SELECT
        l.loan_id,
        l.loan_amount,
        l.int_rate,
        l.installment,
        l.loan_status,

        NTILE(5) OVER (
            ORDER BY c.annual_inc
        ) AS income_band,

        (l.installment / (c.annual_inc / 12.0)) * 100
            AS estimated_pti

    FROM loan l
    JOIN customer c
        ON l.customer_id = c.customer_id

    WHERE c.annual_inc IS NOT NULL
      AND c.annual_inc > 0
) AS borrower_data

GROUP BY income_band
ORDER BY income_band;
-- =====================================================
-- =====================================================
-- Q10: DELINQUENT LOAN MONITORING
-- Objective:
-- Identify currently delinquent loans across
-- In Grace Period, Late 16–30 and Late 31–120 statuses.
-- Retrieve borrower and loan details, calculate PTI,
-- rank loans within each state by delinquency severity
-- and funded amount using DENSE_RANK(), and return
-- the top 10 loans per state.
-- Also calculate total amount at risk by loan status.
-- =====================================================
USE goldman_sachs;

WITH delinquent_loans AS (
    SELECT
        l.loan_id,
        l.customer_id,
        l.state,
        l.grade,
        l.loan_amount,
        l.funded_amount,
        l.installment,
        l.loan_status,

        ROUND(
            (l.installment / (c.annual_inc / 12.0)) * 100,
            2
        ) AS estimated_pti,

        CASE
            WHEN l.loan_status = 'Late (31-120 days)' THEN 1
            WHEN l.loan_status = 'Late (16-30 days)' THEN 2
            WHEN l.loan_status = 'In Grace Period' THEN 3
        END AS severity_priority

    FROM loan l
    JOIN customer c
        ON l.customer_id = c.customer_id

    WHERE l.loan_status IN (
        'In Grace Period',
        'Late (16-30 days)',
        'Late (31-120 days)'
    )
      AND c.annual_inc > 0
),

ranked_loans AS (
    SELECT
        *,
        DENSE_RANK() OVER (
            PARTITION BY state
            ORDER BY
                severity_priority ASC,
                funded_amount DESC
        ) AS state_rank

    FROM delinquent_loans
)

SELECT
    customer_id,
    state,
    grade,
    loan_amount,
    installment,
    estimated_pti,
    loan_status,
    funded_amount,
    state_rank

FROM ranked_loans
WHERE state_rank <= 10
ORDER BY state, state_rank;
SELECT
    loan_status,
    COUNT(*) AS total_delinquent_loans,
    ROUND(SUM(funded_amount), 2) AS total_funded_amount_at_risk,
    ROUND(AVG(funded_amount), 2) AS avg_funded_amount

FROM loan

WHERE loan_status IN (
    'In Grace Period',
    'Late (16-30 days)',
    'Late (31-120 days)'
)

GROUP BY loan_status

ORDER BY
    CASE loan_status
        WHEN 'Late (31-120 days)' THEN 1
        WHEN 'Late (16-30 days)' THEN 2
        WHEN 'In Grace Period' THEN 3
    END;
                                                                          -- =====================================================
-- ===============================================================================================================================================================






