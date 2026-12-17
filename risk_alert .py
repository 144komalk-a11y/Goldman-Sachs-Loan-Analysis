"""
risk_alert.py - weekly high-risk loan watchlist (Part 4, Task B, Option 2)

Usage:
    python risk_alert.py                 # reads loans_clean.csv in the same folder
    python risk_alert.py new_file.csv    # reads a different file, no code changes

High-risk rule (from the brief), applied to OPEN loans only:
    loan_status is "Late (31-120 days)"
    OR (grade is E, F or G AND PTI > 15%)

Outputs (overwritten on every run, written next to the input file):
    high_risk_watchlist.csv   loans sorted by severity, then amount at risk
    risk_summary.txt          totals by state, grade, status + a ready-to-paste LLM prompt
    risk_by_state.png         top 10 states by amount at risk

Libraries: pandas, numpy, matplotlib and Python built-ins only.
"""
import os
import sys
from datetime import date

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

DEFAULT_FILE = "loans_clean.csv"
CLOSED = ["Fully Paid", "Charged Off", "Default"]  # resolved: nothing left to monitor
LATE_STATUS = "Late (31-120 days)"
RISKY_GRADES = ["E", "F", "G"]
PTI_LIMIT = 0.15  # 15%, PTI is stored as a decimal (0.15 = 15%)
TOP_STATES = 10


def get_input_path():
    # Only accept arguments ending in .csv, so Jupyter's own "-f kernel.json" is ignored.
    args = [a for a in sys.argv[1:] if a.lower().endswith(".csv")]
    return args[0] if args else DEFAULT_FILE


def load(path):
    if not os.path.exists(path):
        sys.exit(f"File not found: {path}\nCurrent folder: {os.getcwd()}")
    df = pd.read_csv(path)

    needed = ["loan_id", "loan_status", "funded_amount", "grade", "state"]
    if "pti" not in df.columns:
        needed += ["installment", "annual_inc"]
    missing = [c for c in needed if c not in df.columns]
    if missing:
        sys.exit(f"Missing columns: {missing}\nColumns found: {list(df.columns)}")

    if "pti" not in df.columns:  # PTI = installment x 12 / annual income
        pti = df["installment"] * 12 / df["annual_inc"]
        df["pti"] = pti.replace([np.inf, -np.inf], np.nan)

    df["loan_status"] = df["loan_status"].astype(str).str.strip()
    df["grade"] = df["grade"].astype(str).str.strip().str.upper()
    df["state"] = df["state"].astype(str).str.strip()
    df["funded_amount"] = pd.to_numeric(df["funded_amount"], errors="coerce").fillna(0)
    df["pti"] = pd.to_numeric(df["pti"], errors="coerce")
    return df


def build_watchlist(df):
    open_loans = df[~df["loan_status"].isin(CLOSED)].copy()
    is_late = open_loans["loan_status"].eq(LATE_STATUS)
    is_stretched = open_loans["grade"].isin(RISKY_GRADES) & (open_loans["pti"] > PTI_LIMIT)

    open_loans["severity"] = np.select([is_late & is_stretched, is_late, is_stretched], [3, 2, 1], default=0)
    open_loans["reason"] = np.select(
        [is_late & is_stretched, is_late, is_stretched],
        ["Late 31-120 + grade E-G with PTI>15%", "Late 31-120", "Grade E-G with PTI>15%"],
        default="",
    )
    watch = open_loans[open_loans["severity"] > 0].copy()
    watch = watch.sort_values(["severity", "funded_amount"], ascending=[False, False])
    watch["pti_pct"] = (watch["pti"] * 100).round(2)
    if "installment" in watch.columns:
        watch["installment"] = watch["installment"].round(2)

    cols = ["loan_id", "loan_status", "grade", "state", "funded_amount", "installment", "pti_pct", "severity", "reason"]
    return watch[[c for c in cols if c in watch.columns]], len(open_loans)


def summarise(watch, key):
    t = watch.groupby(key)["funded_amount"].agg(loans="count", amount="sum")
    return t


def table_text(t, total, sort_by_amount=True, limit=None):
    if sort_by_amount:
        t = t.sort_values("amount", ascending=False)
    if limit:
        t = t.head(limit)
    total = max(total, 1)
    return "\n".join(
        f"{k}: {int(r['loans']):,} loans, ${r['amount']:,.0f} ({100 * r['amount'] / total:.1f}% of amount at risk)"
        for k, r in t.iterrows()
    )


def write_summary(watch, n_open, source, out_dir):
    total_amt = float(watch["funded_amount"].sum())
    by_state = summarise(watch, "state")
    by_grade = summarise(watch, "grade").sort_index()
    by_status = summarise(watch, "loan_status")
    by_sev = summarise(watch, "severity").sort_index(ascending=False)

    state_all = table_text(by_state, total_amt)
    state_top = table_text(by_state, total_amt, limit=TOP_STATES)
    grade_txt = table_text(by_grade, total_amt, sort_by_amount=False)
    status_txt = table_text(by_status, total_amt)
    sev_names = {3: "Late 31-120 AND grade E-G with PTI>15%", 2: "Late 31-120", 1: "Grade E-G with PTI>15% (not late 31-120)"}
    sev_txt = "\n".join(
        f"{sev_names[int(k)]}: {int(r['loans']):,} loans, ${r['amount']:,.0f}" for k, r in by_sev.iterrows()
    )

    prompt = (
        "You are a credit-risk analyst writing the weekly delinquency alert for loan officers.\n"
        "Use only the figures below, exactly as shown. Do not calculate new figures or invent causes.\n\n"
        "High-risk rule: an open loan is flagged if it is Late 31-120 days, or grade E-G with payment-to-income "
        "(installment x 12 / annual income) above 15%.\n"
        "Amount at risk = original funded amount, not the outstanding balance.\n\n"
        f"Total flagged: {len(watch):,} loans, ${total_amt:,.0f} (out of {n_open:,} open loans).\n\n"
        f"By status:\n{status_txt}\n\n"
        f"By grade:\n{grade_txt}\n\n"
        f"Top {TOP_STATES} states by amount at risk:\n{state_top}\n\n"
        "Write: a one-line headline, three key concentrations (state, grade, status) and three actions for "
        "loan officers this week, in under 150 words. End with one line noting that amounts are original "
        "funding, not outstanding balances."
    )

    text = (
        f"RISK SUMMARY - generated {date.today().isoformat()}\n"
        f"Source file: {source}\n"
        f"Rule: open loans that are Late 31-120, or grade E-G with PTI > 15%\n"
        f"Open loans checked: {n_open:,}\n"
        f"High-risk open loans: {len(watch):,}\n"
        f"Funded amount at risk: ${total_amt:,.0f}\n\n"
        f"BY SEVERITY\n{sev_txt}\n\n"
        f"BY STATE (all)\n{state_all}\n\n"
        f"BY GRADE\n{grade_txt}\n\n"
        f"BY STATUS\n{status_txt}\n\n"
        f"{'=' * 60}\nPROMPT FOR AN LLM (paste everything below)\n{'=' * 60}\n{prompt}\n"
    )
    with open(os.path.join(out_dir, "risk_summary.txt"), "w", encoding="utf-8") as f:
        f.write(text)
    return by_state


def save_chart(by_state, out_dir):
    top = by_state.sort_values("amount", ascending=False).head(TOP_STATES).iloc[::-1]
    fig, ax = plt.subplots(figsize=(8, 5))
    if top.empty:
        ax.text(0.5, 0.5, "No high-risk loans found", ha="center", va="center")
        ax.axis("off")
    else:
        ax.barh(top.index, top["amount"] / 1e6, color="#c0392b")
        for i, v in enumerate(top["amount"] / 1e6):
            ax.text(v, i, f" ${v:,.1f}M", va="center", fontsize=9)
        ax.set_xlabel("Funded amount at risk ($ millions)")
        ax.set_title(f"Top {len(top)} states by high-risk amount")
        ax.set_xlim(0, (top["amount"] / 1e6).max() * 1.15)
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "risk_by_state.png"), dpi=150)
    plt.close(fig)


def main():
    path = get_input_path()
    df = load(path)
    out_dir = os.path.dirname(os.path.abspath(path))

    watch, n_open = build_watchlist(df)
    watch.to_csv(os.path.join(out_dir, "high_risk_watchlist.csv"), index=False)
    by_state = write_summary(watch, n_open, os.path.basename(path), out_dir)
    save_chart(by_state, out_dir)

    print(f"Done: {len(watch):,} high-risk open loans (of {n_open:,} open), "
          f"${watch['funded_amount'].sum():,.0f} at risk.")
    print(f"Files written to: {out_dir}")


if __name__ == "__main__":
    main()
