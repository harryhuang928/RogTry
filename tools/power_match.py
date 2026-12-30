"""Small deterministic logistic tree ensemble for matchup residuals only."""
import numpy as np

def correction(model,row):
    total=0.
    for tree in model:
        node=tree
        while isinstance(node,list):
            node=node[2 if row.get(node[0],0)<=node[1] else 3]
        total+=node
    return total

def fit_head(rows,targets,offset,rounds=100):
    # Bins are learned from training rows only. Store cuts in the original units.
    names=sorted(set().union(*(r.keys() for r in rows)))
    matrix=np.array([[r.get(k,0.) for k in names] for r in rows],float)
    n,m=matrix.shape
    edges=[]
    code=np.zeros((n,m),np.int32)
    for j,col in enumerate(matrix.T):
        unique=np.unique(col)
        cuts=(unique[1:]+unique[:-1])/2 if len(unique)<=24 else np.unique(np.quantile(col,np.arange(1,24)/24))
        edges.append(cuts)
        code[:,j]=np.searchsorted(cuts,col,side='left')+24*j
    y=np.asarray(targets)
    pred=np.asarray(offset).copy()
    def sums(idx,values):
        table=np.bincount(code[idx].ravel(),weights=np.repeat(values[idx],m),minlength=m*24)
        return np.cumsum(table.reshape(m,24),axis=1)
    trees=[]
    rng=np.random.default_rng(227)
    for step in range(rounds):
        p=1/(1+np.exp(-np.clip(pred,-32,32)))
        grad=y-p
        hess=p*(1-p)
        selected=rng.uniform(size=m)<.83
        def node(idx,depth):
            g,h=grad[idx].sum(),hess[idx].sum()
            if depth<4 and len(idx)>=80 and h>4:
                left=sums(idx,grad)
                mass=sums(idx,hess)
                right=h-mass
                gain=left**2/(mass+2)+(g-left)**2/(right+2)-g*g/(h+2)
                gain[(mass<1.8)|(right<1.8)]=-1.
                gain[~selected,:]=-1.
                j,b=np.unravel_index(np.argmax(gain),gain.shape)
                if gain[j,b]>.05:
                    mask=code[idx,j]<=j*24+b
                    return [names[j],float(edges[j][b]),node(idx[mask],depth+1),node(idx[~mask],depth+1)]
            value=float(.10*np.clip(g/(h+2),-1.5,1.5))
            pred[idx]+=value
            return value
        trees.append(node(np.arange(n),0))
    return trees
