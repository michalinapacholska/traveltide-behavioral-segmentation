"""Generate portfolio visuals from aggregate results only."""
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import TwoSlopeNorm
from matplotlib.ticker import PercentFormatter
import pandas as pd
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
LABELS={"exclusive_discount":"Exclusive discount","free_checked_bag":"Free checked bag","free_hotel_meal":"Free hotel meal","free_night_with_flight":"Free night + flight","no_cancellation_fees":"No cancellation fees"}
plt.rcParams.update({"font.family":"DejaVu Sans","font.size":11,"axes.spines.top":False,"axes.spines.right":False,"axes.titleweight":"bold","text.color":"#182932","axes.labelcolor":"#182932","xtick.color":"#445b61","ytick.color":"#445b61"})
d=pd.read_csv(ROOT/"results/segment_summary.csv").sort_values("users")
fig,ax=plt.subplots(figsize=(11,4.7),facecolor="white")
bars=ax.barh(d.perk_assigned.map(LABELS),d.pct_users,color=["#8aaba9","#74a19e","#55938e","#348780","#1d6b66"],height=.58)
for b,(_,row) in zip(bars,d.iterrows()):
    ax.text(b.get_width()+.6,b.get_y()+b.get_height()/2,f"{row['users']:,}  |  {row.pct_users:.1f}%",va="center",fontweight="bold")
ax.set_xlim(0,34)
ax.xaxis.set_major_formatter(PercentFormatter(100))
ax.set_xlabel("Share of eligible users")
ax.set_axisbelow(True)
ax.grid(axis="x",alpha=.20)
ax.spines[['left','bottom']].set_visible(False)
ax.tick_params(length=0)
fig.suptitle("Five behavioral segments",x=.06,y=.96,ha="left",fontsize=21,fontweight="bold")
fig.text(.06,.875,"Audited scoring model  •  5,998 users  •  one reward hypothesis per user",fontsize=11,color="#445b61")
fig.subplots_adjust(left=.245,right=.96,top=.76,bottom=.15)
fig.savefig(ROOT/"visualizations/segment_distribution.png",dpi=180,bbox_inches="tight",pad_inches=.24)
plt.close(fig)

m=pd.read_csv(ROOT/"results/segment_driver_lifts.csv")
cols=["pct_flight_discount","avg_checked_bags","long_haul_share","cancel_rate","avg_lead_days","avg_nights","has_children","bundle_rate"]
col_labels=["Flight discount\nflag share","Checked\nbags","Long-haul\nshare","Cancellation\nevent share","Booking\nlead time","Hotel\nnights","Has children\nshare","Bundle\nshare"]
order=pd.read_csv(ROOT/"results/segment_summary.csv").perk_assigned.tolist()
mat=m.pivot(index="perk_assigned",columns="metric",values="relative_difference").loc[order,cols].to_numpy()*100
fig,ax=plt.subplots(figsize=(13,5.25),facecolor="white")
# Intentionally cap colors at +/-100% to preserve variation; labels show exact differences.
im=ax.imshow(np.clip(mat,-100,100),cmap="RdBu",norm=TwoSlopeNorm(vmin=-100,vcenter=0,vmax=100),aspect="auto")
ax.set_xticks(range(len(cols)),col_labels,fontsize=9)
ax.set_yticks(range(len(order)),[LABELS[x] for x in order],fontsize=10)
for i in range(len(order)):
    for j in range(len(cols)):
        v=mat[i,j]
        ax.text(j,i,f"{v:+.0f}%",ha="center",va="center",fontweight="bold",fontsize=10,color="white" if abs(v)>58 else "#182932")
ax.tick_params(length=0)
for sp in ax.spines.values():sp.set_visible(False)
ax.set_xticks(np.arange(-.5,len(cols),1),minor=True)
ax.set_yticks(np.arange(-.5,len(order),1),minor=True)
ax.grid(which="minor",color="white",linewidth=2)
ax.tick_params(which="minor",bottom=False,left=False)
cbar=fig.colorbar(im,ax=ax,orientation="horizontal",fraction=.075,pad=.17,aspect=45,ticks=[-100,-50,0,50,100])
cbar.set_ticklabels(["≤ −100%","−50%","0%","+50%","≥ +100%"])
cbar.set_label("Relative difference from overall cohort mean (descriptive; not causal)")
fig.suptitle("Behavioral profiles by reward hypothesis",x=.04,y=.97,ha="left",fontsize=20,fontweight="bold")
fig.text(.04,.90,"Selected drivers  •  color capped at ±100%; cell labels retain actual differences",fontsize=11,color="#445b61")
fig.subplots_adjust(left=.19,right=.98,top=.80,bottom=.21)
fig.savefig(ROOT/"visualizations/behavioral_profiles.png",dpi=180,bbox_inches="tight",pad_inches=.24)
plt.close(fig)
