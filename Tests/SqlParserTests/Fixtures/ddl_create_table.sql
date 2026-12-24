-- DDL: CREATE TABLE with column types and constraints
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) UNIQUE,
    salary DECIMAL(10, 2) DEFAULT 0.00,
    department_id INTEGER,
    hire_date DATE NOT NULL,
    is_active BOOLEAN DEFAULT TRUE,
    bio TEXT,
    photo BLOB,
    CONSTRAINT fk_department FOREIGN KEY (department_id) REFERENCES departments(id),
    CONSTRAINT chk_salary CHECK (salary >= 0)
);

CREATE TABLE departments (
    id INTEGER PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    budget NUMERIC(15, 2)
);

DROP TABLE IF EXISTS temp_employees;

ALTER TABLE employees ADD COLUMN middle_name VARCHAR(100);
