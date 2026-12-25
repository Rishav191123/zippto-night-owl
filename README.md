# zippto-night-owl
Are Zippto's late-night (12–4 AM) orders making or losing money? Data cleaning, unit economics, A/B test analysis and dashboard.
## Dashboard
Live link: https://datastudio.google.com/reporting/76ce83f0-5719-415e-a06f-7947eb39fe50/page/XGyFG

![Dashboard](screenshot/dashboard_new.png)


## Result
- Night orders lose Rs 24.36 per order after store cost. Day orders make Rs 94.88.
- Free delivery raised night orders per user by 14.85%, but cut margin per order by Rs 24.70 (before store cost).
- Decision: no free delivery rollout; trial fewer night stores in Gurugram and Hyderabad.

## Report
[Project report (PDF)](Zippto_Night_Owl_report_final.pdf)

## Files
- `clean.py`, `setup.sql`: data cleaning
- `answers.sql`: the 12 questions and extra checks
- `experiment_ci.py`: confidence intervals (needs `dashboard_orders_v3.csv`, not uploaded as CSV files are excluded)
