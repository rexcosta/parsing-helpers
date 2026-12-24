-- Oracle dialect: MINUS instead of EXCEPT, ROWNUM
SELECT employee_id, first_name, last_name
FROM employees
WHERE department_id = 10
  AND ROWNUM <= 50
ORDER BY last_name;

SELECT department_id FROM employees
MINUS
SELECT department_id FROM contractors;

INSERT INTO audit_trail (action, user_id)
VALUES ('LOGIN', 100)
RETURNING id INTO :new_id;

TRUNCATE TABLE temp_data;
