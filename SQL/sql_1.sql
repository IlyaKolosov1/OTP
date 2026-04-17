-- SQL-1. Эффективность стратегий в первые 7 дней

-- Соберите итоговую таблицу по `strategy_name` со следующими полями:

-- * `strategy_name`
-- * `total_cases`
-- * `contacted_cases_7d`
-- * `paid_cases_7d`
-- * `collected_amount_7d`
-- * `avg_collected_per_paid_case_7d`
-- * `collection_rate_7d` = `collected_amount_7d / sum(principal_amount)`

-- Используем CTE для удобства и читаемости запроса.

WITH

-- 1. Запрос для получения всех кейсов за февраль 2026 года из collection_cases

cases_feb AS (
    SELECT
        case_id,
        account_id,
        start_date,
        strategy_name
    FROM
        collection_cases
    WHERE
        -- Анализируем только кейсы со `start_date` в интервале `2026-02-01` - `2026-02-28`.
        start_date BETWEEN TO_DATE('2026-02-01', 'YYYY-MM-DD') AND TO_DATE('2026-02-28', 'YYYY-MM-DD')
),

-- 2. Кейс считается "контактированным", если по нему был хотя бы один контакт
-- в окне от `start_date` до `start_date + 6 дней` включительно.

contacted_cases AS (
    SELECT
        c.case_id,
        COUNT(e.event_id) AS contact_events_7d
    FROM
        cases_feb c
    LEFT JOIN
        contact_events e
        ON e.case_id = c.case_id
       AND e.event_dttm >= c.start_date
       AND e.event_dttm < c.start_date + 7
    GROUP BY
        c.case_id
),

-- 3. Кейс считается "оплаченным", если по его `account_id` был хотя бы один платеж
-- с положительной суммой в окне от `start_date` до `start_date + 6 дней` включительно.
-- Также здесь считаем общую сумму положительных платежей в этом окне.

paid_cases AS (
    SELECT
        c.case_id,
        c.account_id,
        NVL(SUM(p.payment_amount), 0) AS collected_amount_7d
    FROM
        cases_feb c
    LEFT JOIN
        payments p
        ON p.account_id = c.account_id
       AND p.payment_dttm >= c.start_date
       AND p.payment_dttm < c.start_date + 7
       AND p.payment_amount > 0
    GROUP BY
        c.case_id,
        c.account_id
),

-- 4. Подтягиваем сумму долга из accounts и собираем все рассчитанные признаки в одну таблицу.
-- На этом этапе формируем признаки на уровне одного кейса.

cases_enriched AS (
    SELECT
        cf.case_id,
        cf.strategy_name,
        CASE
            WHEN cc.contact_events_7d > 0 THEN 1
            ELSE 0
        END AS is_contacted,
        CASE
            WHEN pc.collected_amount_7d > 0 THEN 1
            ELSE 0
        END AS is_paid,
        pc.collected_amount_7d,
        NVL(a.principal_amount, 0) AS principal_amount
    FROM
        cases_feb cf
    LEFT JOIN
        contacted_cases cc
        ON cc.case_id = cf.case_id
    LEFT JOIN
        paid_cases pc
        ON pc.case_id = cf.case_id
    LEFT JOIN
        accounts a
        ON a.account_id = cf.account_id
)

-- 5. Финальная агрегация по strategy_name.
-- Считаем количество кейсов, количество контактированных и оплаченных кейсов,
-- сумму сборов, среднюю сумму на оплаченный кейс и долю собранного от общей суммы долга.

SELECT
    strategy_name,
    COUNT(*) AS total_cases,
    SUM(is_contacted) AS contacted_cases_7d,
    SUM(is_paid) AS paid_cases_7d,
    SUM(collected_amount_7d) AS collected_amount_7d,
    ROUND(
        SUM(collected_amount_7d) / NULLIF(SUM(is_paid), 0),
        2
    ) AS avg_collected_per_paid_case_7d,
    ROUND(
        SUM(collected_amount_7d) / NULLIF(SUM(principal_amount), 0),
        4
    ) AS collection_rate_7d
FROM
    cases_enriched
GROUP BY
    strategy_name
ORDER BY
    strategy_name;

-- Логика запроса: 
-- 1. Собираем все кейсы за февраль 2026 года
-- 2. Определяем, какие кейсы были контактированы и оплачены в течение первых 7 дней
-- 3. Рассчитываем такие метрики, как общая сумма собранных средств, средняя сумма на оплаченный кейс 
-- и доля собранного от общей суммы долга для каждой стратегии.