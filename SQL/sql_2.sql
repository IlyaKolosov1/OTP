-- SQL-2. Последний контакт по кейсу и оплата после него

-- Для каждого `case_id` нужно:
-- * определить последний контакт по `event_dttm`
-- * проверить, была ли по `account_id` хотя бы одна положительная оплата
-- * в окне от даты последнего контакта до `+4 дней` включительно
-- * если оплат было несколько, посчитать их суммарную сумму
-- * кейсы без контактов в результат не включаем

-- Используем CTE для удобства и читаемости запроса.

WITH

-- 1. Получаем все кейсы за март 2026 года из collection_cases

cases_mar AS (
    SELECT
        case_id,
        account_id,
        start_date,
        strategy_name
    FROM
        collection_cases
    WHERE
        start_date BETWEEN TO_DATE('2026-03-01', 'YYYY-MM-DD') AND TO_DATE('2026-03-31', 'YYYY-MM-DD')
),

-- 2. Для каждого кейса находим все контакты и нумеруем их
-- так, чтобы самый последний контакт имел rn = 1

contacts_ranked AS (
    SELECT
        c.case_id,
        c.account_id,
        c.strategy_name,
        e.event_dttm,
        e.channel,
        e.contact_result,
        ROW_NUMBER() OVER (
            PARTITION BY c.case_id
            ORDER BY e.event_dttm DESC, e.event_id DESC
        ) AS rn
    FROM
        cases_mar c
    INNER JOIN
        contact_events e
        ON e.case_id = c.case_id
),

-- 3. Оставляем только последний контакт по каждому кейсу
-- Здесь сразу получаем дату/время последнего контакта, канал и результат контакта

last_contacts AS (
    SELECT
        case_id,
        account_id,
        strategy_name,
        event_dttm AS last_contact_dttm,
        channel AS last_channel,
        contact_result AS last_contact_result
    FROM
        contacts_ranked
    WHERE
        rn = 1
),

-- 4. Считаем оплаты после последнего контакта в окне 5 дней:
-- день контакта + еще 4 дня включительно
-- Учитываем только положительные платежи

payments_after_last_contact AS (
    SELECT
        lc.case_id,
        NVL(SUM(p.payment_amount), 0) AS payment_amount_5d
    FROM
        last_contacts lc
    LEFT JOIN
        payments p
        ON p.account_id = lc.account_id
       AND TRUNC(p.payment_dttm) BETWEEN TRUNC(lc.last_contact_dttm)
                                    AND TRUNC(lc.last_contact_dttm) + 4
       AND p.payment_amount > 0
    GROUP BY
        lc.case_id
)

-- 5. Финальный результат по каждому кейсу
-- Формируем флаг наличия оплаты и выводим сумму оплат в окне

SELECT
    lc.case_id,
    lc.account_id,
    lc.strategy_name,
    lc.last_contact_dttm,
    lc.last_channel,
    lc.last_contact_result,
    CASE
        WHEN palc.payment_amount_5d > 0 THEN 1
        ELSE 0
    END AS payment_in_5d_flag,
    palc.payment_amount_5d
FROM
    last_contacts lc
LEFT JOIN
    payments_after_last_contact palc
    ON palc.case_id = lc.case_id
ORDER BY
    lc.case_id;

-- Логика запроса: 
-- 1. Выбираем кейсы за март 2026 года
-- 2. Находим последний контакт по каждому кейсу
-- 3. Проверяем, была ли оплата после последнего контакта в течение 5 дней
-- 4. Выводим результат с флагом наличия оплаты и суммой оплат