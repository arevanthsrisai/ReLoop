"""Run with uv run --with bcrypt --with 'psycopg[binary]' tool/seed.py.
Provide NEON_URL, DEMO_OWNER and DEMO_PASSWORD through a secure environment.
"""
import os, json, bcrypt, psycopg
from psycopg.types.json import Jsonb

def seed(s):
    host,=[u for u in s['users'] if u['email']==os.environ['DEMO_OWNER'].lower() and u['role']=='Household']
    if 'judging26' in s:
        assert s['judging26']['host']==host['id']
        return False
    for key in ('orders','supplies','demands','trips','offers'):
        assert not any(x['scope']==-26 for x in s.setdefault(key,[]))
    def uid():
        i=s['next'];s['next']+=1;return i
    people={'host':(host['id'],'Guntur household','Guntur')}
    def actor(key,role,name,city='Guntur',login=False):
        email=key+('@test.com' if login else '@demo.invalid')
        assert not any(u['email']==email for u in s['users'])
        ident=uid();people[key]=(ident,name,city)
        pw=os.environ['DEMO_PASSWORD'].encode() if login else os.urandom(32).hex().encode()
        s['users'].append(dict(id=ident,email=email,role=role,name=name,location=city,judgingOnly=True,password=bcrypt.hashpw(pw,bcrypt.gensalt(10)).decode()))
    actor('household','Household','Lakshmi • Brodipet',login=True)
    actor('industry','Industry','Krishna Circular Works','Vijayawada',True)
    actor('transport','Transporter','NH16 Shared Freight','Guntur',True)
    actor('recycler','Recycler','Delta Reprocessors','Mangalagiri',True)
    actor('collector','Collector','Green Lane Collections','Guntur',True)
    for a in [('homes','Household','Tadepalli Homes','Tadepalli'),('flats','Household','Vidhya Apartments','Mangalagiri'),('mill','Industry','Palnadu Fibre Mill','Guntur'),('resin','Recycler','Coastal Resin Recovery','Vijayawada'),('pickup','Collector','Canal Road Collectors','Tadepalli'),('van','Transporter','Krishna Mini Trucks','Mangalagiri')]:actor(*a)
    def add(k,who,**fields):
        i,name,city=people[who];row=dict(id=uid(),scope=-26,owner=i,name=name,location=city);row.update(fields);s[k].append(row);return row
    lots=[]
    def lot(owner,mat,kg,price,title,img):
        x=add('supplies',owner,material=mat,kg=kg,originalKg=kg,price=price,listingTitle=title,image=img,description='Sorted for pickup • '+people[owner][2]);lots.append(x);return x
    for owner,kg,title in [('host',10,'Clear water bottles'),('household',20,'Sorted beverage bottles'),('collector',15,'PET collection sacks'),('flats',30,'Apartment bottle drive'),('homes',25,'Clear PET containers')]:lot(owner,'PET',kg,24,title,'bottles')
    for mat,img,price,titles in [('HDPE','jug',27,['Detergent containers','Milk jugs','Shampoo bottles']),('Cardboard','box',9,['Flattened shipping boxes','Corrugated cartons','Appliance cartons','Dry packing boxes']),('Steel','metal',28,['Steel offcuts','Steel shelving','Steel rods']),('Aluminium','can',82,['Drink cans','Aluminium cans']),('Wood','wood',12,['Packing timber','Pallet boards','Pine offcuts']),('Textiles','cloth',14,['Cotton remnants','Cotton shirts','Cotton bed linen']),('Reusable','chair',35,['Stackable chairs','Spare study chairs','Canteen chairs'])]:
        for j,title in enumerate(titles):lot(['host','household','pickup','flats'][j],mat,[12,18,24,15][j],price+j,title,img)
    demands=[]
    for i,(m,kg,rate,buyer) in enumerate([('Cardboard',45,14,'mill'),('HDPE',40,34,'resin'),('Steel',42,35,'industry'),('Wood',40,17,'mill'),('Textiles',45,21,'recycler'),('Reusable',25,44,'industry'),('Aluminium',25,99,'recycler'),('Cardboard',20,13,'recycler'),('PET',100,32,'industry')]):
        demands.append(add('demands',buyer,material=m,kg=kg,price=rate,description='Consolidated collection • '+people[buyer][2]))
    for city in ['Vijayawada','Guntur','Mangalagiri']:
        for key,cost,km in [('transport',380,6),('van',550,14)]:add('trips',key,capacity=300,cost=cost,km=km,location=city,origin='Guntur' if city!='Guntur' else 'Tadepalli')
    for item in [lots[0],lots[1],lots[8],lots[9],lots[5]]:
        for who,delta in [('recycler',2),('industry',4)]:add('offers',who,seller=item['owner'],supplyId=item['id'],title=item['listingTitle'],price=item['price']+delta,kg=item['kg'],status='Pending')
    for i,(m,img,buyer,stage) in enumerate([('Paper','box','mill','Delivered'),('Metal','metal','industry','Delivered'),('Textiles','cloth','recycler','Collected'),('Wood','wood','industry','Accepted')]):
        parts=[]
        for who,q in [('host',8+i),('household',10),('collector',15)]:
            x=lot(who,m,q,10,'Previous '+m+' collection',img);x['kg']=0
            parts.append({**{k:x[k] for k in ('owner','name','location','id')},'kg':q})
        d=add('demands',buyer,material=m,kg=0,originalKg=sum(p['kg'] for p in parts),price=22)
        t=add('trips','transport',capacity=0,location=d['location'],cost=300,km=5)
        add('orders',buyer,material=m,kg=d['originalKg'],parts=parts,carrier=t['owner'],trip=t['name'],cost=t['cost'],solo=540,location=d['location'],status=stage,updated=f'2026-12-{12+i} • illustrative',tripId=t['id'],demandId=d['id'])
    s['judging26']={'host':host['id']};return True

if __name__=='__main__':
    with psycopg.connect(os.environ['NEON_URL']) as db:
        assert db.info.host=='ep-flat-tooth-bg5u9dha.c-9.eu-central-1.aws.neon.tech'
        s=db.execute('SELECT data FROM loop_state WHERE id=1 FOR UPDATE').fetchone()[0]
        prior=json.loads(json.dumps(s));changed=seed(s)
        for key,items in prior.items():
            if isinstance(items,list):assert s[key][:len(items)]==items
        if changed:db.execute('UPDATE loop_state SET data=%s WHERE id=1',(Jsonb(s),))
        print('Added' if changed else 'Already present', {k:sum(x['scope']==-26 and x.get('kg',1)>0 and x.get('capacity',1)>0 for x in s[k]) for k in ['supplies','demands','orders','trips','offers']})
