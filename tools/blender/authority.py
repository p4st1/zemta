"""Authority: procedural shark brawler, Blender 5.x. No external assets."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from hero_common import *

CLIPS={'idle':60,'walk':24,'attack':27,'cast':18,'pull':20,'sit':40,'hide':9,'death':36}
SKIN='#708599'; BELLY='#E6E6DB'; SHIRT='#F2F2EB'; PANTS='#121214'; CAP='#4D4742'; STEEL='#6B6B70'; SHOE='#292626'


def make():
    clear_scene()
    spec=[bone('hips',(0,0,.98),(0,0,1.10)),bone('spine',(0,0,1.10),(0,0,1.30),'hips'),bone('chest',(0,0,1.30),(0,0,1.53),'spine'),bone('neck',(0,0,1.53),(0,.03,1.63),'chest'),bone('head',(0,.03,1.63),(0,.06,1.84),'neck'),bone('tail.0',(0,-.17,1.02),(0,-.48,.88),'hips'),bone('tail.1',(0,-.48,.88),(0,-.82,.81),'tail.0')]
    for side,sign in [('L',-1),('R',1)]:
        x=sign
        spec += [bone('upper_arm.'+side,(x*.31,.005,1.43),(x*.43,.10,1.13),'chest'),bone('forearm.'+side,(x*.43,.10,1.13),(x*.25,.39,1.20),'upper_arm.'+side),bone('hand.'+side,(x*.25,.39,1.20),(x*.14,.49,1.24),'forearm.'+side),bone('thigh.'+side,(x*.16,0,1.00),(x*.19,.01,.57),'hips'),bone('shin.'+side,(x*.19,.01,.57),(x*.21,-.01,.14),'thigh.'+side),bone('foot.'+side,(x*.21,-.01,.14),(x*.21,.19,.075),'shin.'+side),socket('cuff.'+side,(x*.17,.40,1.20),'forearm.'+side)]
    spec += [socket('head_socket',(0,.025,1.98),'head'),socket('mug_socket',(.12,.51,1.28),'hand.R')]
    rig=armature('Authority',spec); b=Mesh()
    skin=material('Shark skin',SKIN); cloth=material('Worn cotton',SHIRT,.93); pants=material('Track pants',PANTS,.85); metal=material('Iron',STEEL,.39,.65); rubber=material('Slippers',SHOE,.92); cap=material('Cap',CAP,.88); eye=material('Eyes','#F4EEE0',.38)
    E=b.ellipsoid; T=b.tube
    # Broad, tapered torso with its integrated tank-top color pattern.
    def torso_col(i,j,p):
        # Armholes and low scoop neckline, warm stains on chest/belly.
        z=p.z; x=p.x; y=p.y
        if z>1.47 and (abs(x)>.20 or (y>.05 and abs(x)<.14)): return BELLY if y>0 else SKIN
        if y>.12 and ((x+.09)**2+(z-1.18)**2<.009 or (x-.12)**2+(z-1.39)**2<.003): return '#D0BC77'
        return mix(SHIRT,'#C6C9C4',.16+.10*sin(j*1.9+i*2.7))
    T([(0,0,z) for z in (.94,1.02,1.12,1.24,1.36,1.45,1.53,1.57)],[(.20,.14),(.27,.20),(.31,.24),(.32,.23),(.36,.20),(.37,.17),(.26,.13),(.15,.12)],['hips','hips',{'hips':.35,'spine':.65},'spine',{'spine':.35,'chest':.65},'chest','chest','neck'],SHIRT,cloth,24,torso_col)
    E((0,0,.97),(.28,.18,.13),'hips',PANTS,pants,20,10)
    T([(0,0,.99),(0,0,1.045)],[(.285,.186),(.282,.182)],['hips']*2,'#D6D0BC',cloth,24)
    E((0,.01,1.57),(.14,.125,.12),'neck',BELLY,skin)
    # Swept dorsal fin visible from overhead.
    b.prism([(0,-.15,1.30),(0,-.18,1.58),(0,-.40,1.72),(0,-.35,1.43),(0,-.26,1.29)],.07,'chest',SKIN,skin)
    # Shark head: large wedge, light jaw and extended broad muzzle.
    E((0,.045,1.73),(.265,.225,.21),'head',SKIN,skin,24,14,tint=lambda x,y,z,p:mix(SKIN,BELLY,max(0,min(1,(-z-.05)*2.2))))
    E((0,.213,1.70),(.245,.235,.115),'head',SKIN,skin,24,12,tint=lambda x,y,z,p:mix(SKIN,BELLY,max(0,min(1,-z*2))))
    E((0,.18,1.63),(.215,.195,.065),'head',BELLY,skin,20,10)
    # Curved dark mouth seam and paired nostrils, non-graphic stylization.
    T([(-.19,.259,1.65),(-.13,.345,1.645),(0,.383,1.642),(.13,.345,1.645),(.19,.259,1.65)],[.010]*5,['head']*5,'#333541',cap,7)
    for sign in (-1,1):
        E((sign*.10,.405,1.73),(.023,.011,.012),'head','#354653',cap,10,6)
        center=(sign*.155,.209,1.795)
        def blink(p,c=center): return (p.x,p.y,c[2]+(p.z-c[2])*.06)
        E(center,(.082,.071,.061),'head','#F7F5EB',eye,16,10,blink=blink)
        E((sign*.151,.269,1.798),(.035,.020,.043),'head','#222431',eye,12,8,blink=blink)
        E((sign*.141,.286,1.814),(.011,.005,.012),'head','#FFFFFF',eye,8,5,blink=blink)
        E((sign*.155,.205,1.849),(.091,.059,.026),'head','#52677E',skin,12,7)
        # Three small gill markings on each side.
        for k in range(3):
            y=.025-k*.044; T([(sign*.245,y,1.74),(sign*.255,y-.015,1.71),(sign*.24,y-.020,1.68)],[.007,.008,.005],['head']*3,'#405367',skin,6)
    # Cap crown, contrasting band and broad forward visor.
    E((0,-.012,1.875),(.25,.21,.115),'head',CAP,cap,24,10,tint=lambda x,y,z,p:mix(CAP,'#73675C',.24*max(0,z)))
    T([(0,-.012,1.865),(0,-.012,1.885)],[(.25,.211),(.247,.209)],['head']*2,'#373333',cap,24)
    E((0,.215,1.863),(.255,.205,.026),'head',CAP,cap,24,8)
    E((0,-.012,1.982),(.022,.022,.012),'head','#777069',cap,10,6)
    # Tail with two clearly separated fin lobes.
    T([(0,-.14,1.04),(0,-.30,.98),(0,-.48,.88),(0,-.65,.83),(0,-.82,.81)],[.14,.12,.087,.06,.035],['tail.0','tail.0',{'tail.0':.5,'tail.1':.5},'tail.1','tail.1'],SKIN,skin,16)
    b.prism([(0,-.68,.82),(0,-.88,1.07),(0,-1.02,1.16),(0,-.93,.89),(0,-.85,.80)],.044,'tail.1',SKIN,skin)
    b.prism([(0,-.69,.82),(0,-.86,.80),(0,-1.00,.57),(0,-.85,.63)],.034,'tail.1','#62788D',skin)
    for side,sgn in [('L',-1),('R',1)]:
        x=sgn; up='upper_arm.'+side; fore='forearm.'+side; hand='hand.'+side; thigh='thigh.'+side; shin='shin.'+side; foot='foot.'+side
        T([(x*.30,0,1.45),(x*.38,.015,1.38),(x*.45,.055,1.24),(x*.43,.10,1.13),(x*.35,.25,1.15),(x*.25,.39,1.20)],[.115,.155,.14,.103,.119,.081],[{'chest':.3,up:.7},up,up,{up:.5,fore:.5},fore,fore],SKIN,skin,18,lambda i,j,p:mix(SKIN,'#9BAEB9',.18+.1*sin(j*.8)))
        E((x*.185,.45,1.225),(.105,.103,.090),hand,SKIN,skin,16,10)
        for k in range(3): E((x*(.13+.045*k),.515,1.23),(.033,.035,.038),hand,SKIN,skin,10,6)
        E((x*.12,.437,1.265),(.045,.047,.054),hand,SKIN,skin,12,7)
        # Wide iron cuff with raised rims; there is deliberately no connecting chain.
        a=Vector((x*.27,.365,1.19)); d=Vector((-x*.18,.29,.07)).normalized()
        T([a+d*t for t in (-.050,-.042,-.030,.030,.042,.050)],[.103,.112,.103,.103,.112,.103],[fore]*6,STEEL,metal,18)
        E((x*.166,.40,1.20),(.037,.038,.033),fore,'#98989A',metal,12,8)
        def leg_col(i,j,p):
            # White double stripe on the outer side, separate by a dark seam.
            if sgn*p.x>.28 and (.045<p.y<.078 or -.050<p.y<-.010): return '#E9E9E2'
            return mix(PANTS,'#37383D',.10+.08*(1+sin(j*2.1+i)))
        T([(x*.16,0,.99),(x*.18,0,.87),(x*.19,.01,.67),(x*.19,.01,.57),(x*.20,0,.40),(x*.21,-.01,.23),(x*.21,-.01,.15)],[(.135,.145),(.16,.15),(.135,.125),(.119,.116),(.12,.115),(.105,.098),(.09,.086)],[{'hips':.25,thigh:.75},thigh,thigh,{thigh:.5,shin:.5},shin,shin,shin],PANTS,pants,24,leg_col)
        T([(x*.21,-.01,z) for z in (.15,.165,.22,.235)],[.105,.115,.115,.105],[shin]*4,STEEL,metal,16)
        E((x*.21,.095,.043),(.134,.23,.043),foot,SHOE,rubber,20,8)
        E((x*.21,.118,.089),(.115,.151,.068),foot,SKIN,skin,16,8)
        E((x*.21,.075,.119),(.122,.085,.043),foot,SHOE,rubber,16,8)
    body=b.build('Authority',rig,blink=True)
    channels=[s[0] for s in spec if s[4]]
    def pose(name,f,n):
        t=f/n; wave=sin(2*pi*t); co=cos(2*pi*t); v={}
        if name=='idle':
            v['chest']=P((1.6*wave,0,0),s=(1+.018*wave,1+.012*wave,1+.018*wave)); v['head']=P((-.8*wave,0,1.2*wave)); v['tail.0']=P((0,0,9*wave)); v['tail.1']=P((0,0,12*sin(2*pi*t+.5)))
        elif name=='walk':
            v['hips']=P((0,4*wave,0),(0,0,.035*(1-cos(4*pi*t)))); v['chest']=P((-4, -4*wave, -3*wave)); v['head']=P((3,0,2*wave)); v['tail.0']=P((0,0,17*wave)); v['tail.1']=P((0,0,20*sin(2*pi*t+.6)))
            for sd,sg in [('L',-1),('R',1)]:
                w=sg*wave; v['thigh.'+sd]=P((-25*w,0,0)); v['shin.'+sd]=P((max(0,w)*32,0,0)); v['foot.'+sd]=P((-7*w,0,0)); v['upper_arm.'+sd]=P((-4,0,0))
        elif name=='attack':
            # Anticipation at 6, contact at 12, then recover.
            if f<=6: a=f/6; raise_arm=95*a; tilt=11*a
            elif f<=12: a=(f-6)/6; raise_arm=95-133*a; tilt=11-30*a
            else: a=(n-f)/(n-12); raise_arm=-38*a; tilt=-19*a
            v['chest']=P((tilt,0,0)); v['head']=P((-tilt*.3,0,0)); v['hips']=P((tilt*.25,0,0),(0,0,-.045*abs(tilt)/19)); v['tail.0']=P((0,0,tilt*.5))
            for sd in ('L','R'): v['upper_arm.'+sd]=P((raise_arm,0,0)); v['forearm.'+sd]=P((15*abs(raise_arm)/95,0,0)); v['hand.'+sd]=P((10*abs(raise_arm)/95,0,0))
        elif name=='cast':
            a=pulse(f,7,n); v['chest']=P((-8*a,0,0))
            for sd in ('L','R'): v['upper_arm.'+sd]=P((23*a,0,0)); v['forearm.'+sd]=P((-18*a,0,0))
        elif name=='pull':
            a=.5+.5*wave; v['chest']=P((-13+5*wave,0,0)); v['hips']=P((3,0,0),(0,0,-.08)); v['head']=P((8,0,0))
            for sd in ('L','R'): v['upper_arm.'+sd]=P((8+18*a,0,0)); v['forearm.'+sd]=P((18+28*a,0,0)); v['thigh.'+sd]=P((12,0,0)); v['shin.'+sd]=P((-24,0,0))
        elif name in ('sit','hide'):
            a=1 if name=='sit' else min(1,t*1.1); sip=(.5+.5*wave) if name=='sit' else 0
            v['hips']=P((0,0,0),(0,0,-.43*a)); v['spine']=P((-12*a,0,0)); v['chest']=P((-10*a,0,0)); v['head']=P(((-9-12*sip)*a,0,0)); v['tail.0']=P((20*a,0,0)); v['tail.1']=P((-18*a,0,0))
            for sd,sg in [('L',-1),('R',1)]:
                v['thigh.'+sd]=P((60*a,sg*9*a,0)); v['shin.'+sd]=P((-105*a,0,0)); v['foot.'+sd]=P((45*a,0,0)); v['upper_arm.'+sd]=P(((34+10*sip)*a,0,0)); v['forearm.'+sd]=P(((31+9*sip)*a,0,0))
        elif name=='death':
            a=min(1,t/.72); a=a*a*(3-2*a); v['hips']=P((82*a,0,0),(0,-.12*a,-.80*a)); v['chest']=P((8*a,0,0)); v['tail.0']=P((0,0,20*sin(t*8*pi)*(1-t))); v['tail.1']=P((0,0,-26*sin(t*9*pi)*(1-t)))
            for sd,sg in [('L',-1),('R',1)]: v['upper_arm.'+sd]=P((16*a,0,sg*18*a)); v['thigh.'+sd]=P((-8*a,0,0)); v['shin.'+sd]=P((13*a,0,0))
        return v
    actions=[action(rig,k,n,channels,lambda f,N,k=k:pose(k,f,N),k in ('idle','walk','pull','sit')) for k,n in CLIPS.items()]
    return rig,[body],actions,[s[0] for s in spec if not s[4]]

if __name__=='__main__':
    out=args('assets/heroes/authority/authority.glb').out
    rig,meshes,actions,sockets=make()
    finish(out,rig,meshes,actions,CLIPS,sockets,2.0,events={'attack_contact':12})
