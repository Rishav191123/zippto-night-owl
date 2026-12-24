# M4: 95% confidence intervals and p-values (normal approximation).
# Input: dashboard_orders_v3.csv (order-level export). User totals 20,902 / 21,098 include users with no night order.
# Conversion rates 21.18% / 21.53% are taken from the earlier SQL result.
import pandas as pd,numpy as np,glob,math
d=pd.read_csv('dashboard_orders_v3.csv')
n=d[d.hour_band=='night'].copy()
n['m']=n.margin+9200/n.groupby(['order_date','city']).gmv.transform('size')
n['wk']=(pd.to_datetime(n.order_date)-pd.Timestamp('2026-09-28')).dt.days//7+1
N={'control':20902,'free_delivery':21098}
def per_user(x,col):
    out={}
    for g,k in N.items():
        s=x[x.experiment_group==g].groupby('customer_id')
        v=(s.size() if col is None else s[col].sum()).values.astype(float)
        v=np.concatenate([v,np.zeros(k-len(v))]); out[g]=(v.mean(),v.var(ddof=1)/k)
    return out
def ratio(x,col):
    out={}
    for g in N:
        s=x[x.experiment_group==g].groupby('customer_id')[col].agg(['sum','size'])
        r=s['sum'].sum()/s['size'].sum(); e=s['sum']-r*s['size']; k=len(s)
        out[g]=(r,e.var(ddof=1)/k/s['size'].mean()**2)
    return out
def show(name,o):
    c,f=o['control'],o['free_delivery'];df=f[0]-c[0];se=math.sqrt(c[1]+f[1])
    print(f"{name}: C={c[0]:.4f} F={f[0]:.4f} diff={df:.4f} CI=({df-1.96*se:.4f},{df+1.96*se:.4f}) p={math.erfc(abs(df/se)/math.sqrt(2)):.2g}")
show('freq',per_user(n,None));show('aov',ratio(n,'gmv'));show('margin/order',ratio(n,'m'));show('margin/user',per_user(n,'m'))
for w in range(1,9): show(f'wk{w}',per_user(n[n.wk==w],None))
show('wk5-8',per_user(n[n.wk>=5],None))
p1,p2=.2118,.2153;se=math.sqrt(p1*(1-p1)/20902+p2*(1-p2)/21098);print('conv',(p2-p1-1.96*se)*100,(p2-p1+1.96*se)*100)
