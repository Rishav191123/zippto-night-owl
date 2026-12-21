import pandas as pd

o = pd.read_csv("orders.csv")
def log(step): print(f"{step:<28}{len(o):>8}")
log("raw")

# 1. Poori tarah same rows hatao
o = o.drop_duplicates()
log("exact duplicates removed")

# 2. legacy_pos ka time UTC hai ('Z'), app ka IST. Sabko IST banao
utc = o.created_at.str.endswith("Z")
t = pd.to_datetime(o.created_at.str.rstrip("Z").str.replace("T", " "))
t[utc] += pd.Timedelta(hours=5, minutes=30)
o["created_ist"] = t

# 3. City ke naam ek jaise karo
names = {"bengaluru":"Bengaluru","bangalore":"Bengaluru","blr":"Bengaluru",
         "mumbai":"Mumbai","bombay":"Mumbai","gurugram":"Gurugram",
         "gurgaon":"Gurugram","hyderabad":"Hyderabad","hyd":"Hyderabad"}
o["city"] = o.city.str.strip().str.lower().map(names)
assert o.city.notna().all()

# Check: same order_id wali rows mein time aur amount match karte hain?
d = o[o.order_id.duplicated(keep=False)]
n = d.groupby("order_id")[["created_ist","gmv","customer_id","status"]].nunique()
print("duplicate ids:", len(n), "| mismatch wale:", int((n > 1).any(axis=1).sum()))

# 4. Ek order app aur legacy dono mein hai to app wali row rakho
o = o.sort_values("source_system").drop_duplicates("order_id")
log("cross-system dups removed")

# 5. Test orders hatao
o = o[~o.is_test]
log("test orders removed")

print("refund rows (abhi rakhe hain):", (o.gmv < 0).sum())
o.to_csv("orders_clean.csv", index=False)
