"""Procedural, deterministic Blender 5.x helpers for the two hero drafts.
Self-contained because the original rock_star.py was not available for inspection.
"""
import argparse, json, math, random, struct, sys
from pathlib import Path
import bpy
from mathutils import Vector, Quaternion
from math import sin, cos, pi


def args(default):
    p = argparse.ArgumentParser()
    p.add_argument('--out', default=default, type=Path)
    return p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])


def clear_scene():
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for pool in (bpy.data.actions, bpy.data.meshes, bpy.data.armatures, bpy.data.materials):
        for item in list(pool):
            if item.users == 0 or pool == bpy.data.actions:
                pool.remove(item)
    sc=bpy.context.scene
    sc.unit_settings.system='METRIC'; sc.unit_settings.scale_length=1
    sc.render.fps=30; sc.render.fps_base=1
    sc.frame_start=0; sc.frame_end=60


def rgb(code):
    if not isinstance(code,str): return tuple(code[:3])
    v=[int(code.lstrip('#')[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in v)


def material(name, color, rough=.72, metal=0, vertex=True):
    m=bpy.data.materials.new(name); m.diffuse_color=(*rgb(color),1)
    m.use_nodes=True; n=m.node_tree.nodes; p=n.get('Principled BSDF')
    p.inputs['Roughness'].default_value=rough; p.inputs['Metallic'].default_value=metal
    p.inputs['Base Color'].default_value=(*rgb(color),1)
    if vertex:
        a=n.new('ShaderNodeVertexColor'); a.layer_name='Tint'
        m.node_tree.links.new(a.outputs['Color'],p.inputs['Base Color'])
    return m


def mix(a,b,t): return tuple(x*(1-t)+y*t for x,y in zip(rgb(a),rgb(b)))


def blend_weights(a,b,t):
    a={a:1.} if isinstance(a,str) else a; b={b:1.} if isinstance(b,str) else b
    return {k:a.get(k,0)*(1-t)+b.get(k,0)*t for k in a.keys()|b.keys()}


class Mesh:
    def __init__(self):
        self.v=[]; self.faces=[]; self.mi=[]; self.colors=[]; self.weights=[]; self.mats=[]; self.blinks={}
    def vert(self,p,c,w,blink=None):
        i=len(self.v); self.v.append(tuple(p)); self.colors.append((*rgb(c),1))
        self.weights.append({w:1.} if isinstance(w,str) else w)
        if blink is not None: self.blinks[i]=tuple(blink)
        return i
    def face(self,ids,m):
        if m not in self.mats: self.mats.append(m)
        self.faces.append(tuple(ids)); self.mi.append(self.mats.index(m))
    def tube(self, centers, radii, weights, col, mat, sides=12, colors=None, phase=0):
        centers=list(map(Vector,centers)); rows=[]
        for i,(p,r,w) in enumerate(zip(centers,radii,weights)):
            tangent=(centers[min(i+1,len(centers)-1)]-centers[max(0,i-1)]).normalized()
            ref=Vector((0,0,1)) if abs(tangent.z)<.94 else Vector((0,1,0))
            a=tangent.cross(ref).normalized(); b=tangent.cross(a).normalized()
            rx,ry=(r,r) if isinstance(r,(int,float)) else r
            row=[]
            for j in range(sides):
                th=2*pi*j/sides+phase; q=p+a*(rx*cos(th))+b*(ry*sin(th))
                color=colors(i,j,q) if colors else col
                row.append(self.vert(q,color,w))
            rows.append(row)
        for l,r in zip(rows,rows[1:]):
            for j in range(sides):
                k=(j+1)%sides; self.face((l[j],l[k],r[k],r[j]),mat)
        self.face(tuple(reversed(rows[0])),mat); self.face(rows[-1],mat)
    def ellipsoid(self,center,scale,w,col,mat,segments=16,rings=10,rot=None,tint=None,blink=None):
        center=Vector(center); rot=rot or Quaternion((0,0,1),0)
        def v(theta,phi):
            x,y,z=sin(theta)*cos(phi),sin(theta)*sin(phi),cos(theta)
            q=center+rot@Vector((x*scale[0],y*scale[1],z*scale[2]))
            c=tint(x,y,z,q) if tint else col
            return self.vert(q,c,w,blink(q) if blink else None)
        top=v(0,0); rows=[]
        for i in range(1,rings): rows.append([v(pi*i/rings,2*pi*j/segments) for j in range(segments)])
        bottom=v(pi,0)
        for j in range(segments):
            k=(j+1)%segments; self.face((top,rows[0][j],rows[0][k]),mat)
            for a,b in zip(rows,rows[1:]): self.face((a[j],b[j],b[k],a[k]),mat)
            self.face((bottom,rows[-1][k],rows[-1][j]),mat)
    def prism(self,points,depth,w,col,mat,axis=(1,0,0)):
        # Beveled-looking tapered fin: thin lens built from a central polygon.
        ps=list(map(Vector,points)); axis=Vector(axis).normalized(); mid=sum(ps,Vector())/len(ps)
        a=[self.vert(p+axis*depth*.30,col,w) for p in ps]
        b=[self.vert(p-axis*depth*.30,col,w) for p in ps]
        ca=self.vert(mid+axis*depth,col,w); cb=self.vert(mid-axis*depth,col,w)
        for j in range(len(ps)):
            k=(j+1)%len(ps); self.face((ca,a[j],a[k]),mat); self.face((cb,b[k],b[j]),mat); self.face((a[k],a[j],b[j],b[k]),mat)
    def build(self,name,rig,blink=False):
        mesh=bpy.data.meshes.new(name); mesh.from_pydata(self.v,[],self.faces); mesh.update()
        ob=bpy.data.objects.new(name,mesh); bpy.context.collection.objects.link(ob)
        for m in self.mats: mesh.materials.append(m)
        for p,i in zip(mesh.polygons,self.mi): p.material_index=i; p.use_smooth=True
        # Recalculate normals for fin polygons and all disconnected shells.
        import bmesh
        bm=bmesh.new(); bm.from_mesh(mesh); bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces)); bm.to_mesh(mesh); bm.free()
        attr=mesh.color_attributes.new(name='Tint',type='BYTE_COLOR',domain='POINT')
        for d,c in zip(attr.data,self.colors): d.color=c
        mesh.color_attributes.active_color_index=0
        mesh.color_attributes.render_color_index=0
        groups={}
        for i,ww in enumerate(self.weights):
            s=sum(ww.values())
            for k,v in sorted(ww.items()):
                if v<=1e-6: continue
                if k not in groups: groups[k]=ob.vertex_groups.new(name=k)
                groups[k].add([i],v/s,'REPLACE')
        ob.parent=rig; mod=ob.modifiers.new('Skin','ARMATURE'); mod.object=rig
        if blink:
            ob.shape_key_add(name='Basis'); sk=ob.shape_key_add(name='Blink')
            for i,v in self.blinks.items(): sk.data[i].co=v
        return ob


def armature(name,spec):
    data=bpy.data.armatures.new(name+'Skeleton'); rig=bpy.data.objects.new(name+'Rig',data)
    bpy.context.collection.objects.link(rig); bpy.context.view_layer.objects.active=rig; rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    for name,head,tail,parent,deform in spec:
        b=data.edit_bones.new(name); b.head=head; b.tail=tail; b.use_deform=deform
        if parent: b.parent=data.edit_bones[parent]
    bpy.ops.object.mode_set(mode='OBJECT')
    for pb in rig.pose.bones: pb.rotation_mode='QUATERNION'
    return rig


def socket(name,pos,parent):
    return (name,pos,(pos[0],pos[1],pos[2]+.07),parent,False)


def bone(name,head,tail,parent=None): return (name,head,tail,parent,True)


def action(rig,name,frames,channels,pose,loop=False):
    """0..frames inclusive = frames / 30 seconds; exact event frame time."""
    ad=rig.animation_data_create(); ad.action=None
    for pb in rig.pose.bones: pb.location=(0,0,0); pb.rotation_quaternion=(1,0,0,0); pb.scale=(1,1,1)
    act=bpy.data.actions.new(name); act.use_fake_user=True; ad.action=act
    for f in range(frames+1):
        # Endpoints sampled from the exact same input in cycles.
        values=pose(0 if loop and f==frames else f,frames)
        for key in channels:
            pb=rig.pose.bones[key]; r,l,s=values.get(key,((0,0,0),(0,0,0),(1,1,1)))
            rest=pb.bone.matrix_local.to_quaternion()
            from mathutils import Euler
            global_rot=Euler(tuple(math.radians(v) for v in r),'XYZ').to_quaternion()
            pb.rotation_quaternion=rest.inverted()@global_rot@rest
            pb.location=rest.inverted()@Vector(l); pb.scale=s
            for prop in ('rotation_quaternion','location','scale'):
                pb.keyframe_insert(data_path=prop,frame=f,group=key)
    return act


def P(r=(0,0,0),l=(0,0,0),s=(1,1,1)): return r,l,s


def pulse(f,peak,end):
    if f<=peak: return sin(pi/2*f/max(peak,1))
    return max(0,cos(pi/2*(f-peak)/max(end-peak,1)))


def export_glb(out,rig,meshes,actions,stumps=()):
    out=Path(out); out.parent.mkdir(parents=True,exist_ok=True)
    for ob in stumps: ob.hide_render=False; ob.hide_set(False)
    bpy.ops.object.select_all(action='DESELECT')
    for ob in [rig,*meshes]: ob.select_set(True)
    bpy.context.view_layer.objects.active=rig; rig.animation_data.action=actions[0]
    bpy.context.scene.frame_set(0)
    opts=dict(filepath=str(out),export_format='GLB',use_selection=True,export_yup=True,
        export_animations=True,export_animation_mode='ACTIONS',export_anim_single_armature=True,
        export_force_sampling=False,export_frame_range=False,export_def_bones=False,
        export_skins=True,export_morph=True,export_morph_normal=False,export_extras=True,
        export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    valid=bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    bpy.ops.export_scene.gltf(**{k:v for k,v in opts.items() if k in valid})
    for ob in stumps: ob.hide_render=True; ob.hide_set(True)
    if stumps: strip_tentacle_tracks(out)
    return inspect_glb(out)


def strip_tentacle_tracks(path):
    """Keep procedural tentacle pose ownership in Godot outside the death action."""
    path=Path(path); data=path.read_bytes(); n,kind=struct.unpack_from('<II',data,12)
    assert kind==0x4e4f534a
    j=json.loads(data[20:20+n]); tail=data[20+n:]; changed=False
    for a in j.get('animations',[]):
        if a.get('name')=='death': continue
        old=a.get('channels',[])
        kept=[ch for ch in old if not j['nodes'][ch['target']['node']].get('name','').startswith('tentacle.')]
        if len(kept)==len(old): continue
        used=sorted({ch['sampler'] for ch in kept}); remap={x:i for i,x in enumerate(used)}
        a['samplers']=[a['samplers'][x] for x in used]
        for ch in kept: ch['sampler']=remap[ch['sampler']]
        a['channels']=kept; changed=True
    if changed:
        raw=json.dumps(j,separators=(',',':'),ensure_ascii=False).encode('utf-8'); raw+=b' '*((-len(raw))%4)
        path.write_bytes(struct.pack('<4sII',b'glTF',2,20+len(raw)+len(tail))+struct.pack('<II',len(raw),0x4e4f534a)+raw+tail)


def inspect_glb(path):
    data=Path(path).read_bytes(); magic,version,total=struct.unpack_from('<4sII',data)
    assert magic==b'glTF' and version==2 and total==len(data)
    n,kind=struct.unpack_from('<II',data,12); assert kind==0x4e4f534a
    j=json.loads(data[20:20+n]); acc=j.get('accessors',[]); triangles=0
    for m in j.get('meshes',[]):
        for p in m['primitives']:
            if p.get('mode',4)==4:
                triangles+=acc[p['indices']]['count']//3 if 'indices' in p else acc[p['attributes']['POSITION']]['count']//3
    return {'bytes':len(data),'triangles':triangles,'nodes':[n.get('name','') for n in j.get('nodes',[])],
        'animations':[a.get('name','') for a in j.get('animations',[])],
        'morphs':[n for m in j.get('meshes',[]) for n in m.get('extras',{}).get('targetNames',[])],
        'has_Tint':any('COLOR_0' in p.get('attributes',{}) for m in j.get('meshes',[]) for p in m['primitives'])}


def render_preview(path,rig,idle,extent=2.2):
    sc=bpy.context.scene; rig.animation_data.action=idle; sc.frame_set(0)
    floor=material('Preview floor','#343E50',vertex=False)
    bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.015)); bpy.context.object.data.materials.append(floor)
    def aim(o,target): o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
    target=(0,0,extent*.43)
    bpy.ops.object.camera_add(location=(3.0,5.5,8.9)); camera=bpy.context.object; aim(camera,target)
    camera.data.type='ORTHO'; camera.data.ortho_scale=extent*1.67; sc.camera=camera
    for name,loc,power,size,color in [('Key',(3,4,6),850,4,(1,.89,.76)),('Fill',(-4,2,3),550,4,(.68,.82,1)),('Rim',(0,-4,5),1050,3,(.8,.87,1))]:
        d=bpy.data.lights.new(name,'AREA'); d.energy=power; d.shape='DISK'; d.size=size; d.color=color
        o=bpy.data.objects.new(name,d); sc.collection.objects.link(o); o.location=loc; aim(o,target)
    if sc.world is None: sc.world=bpy.data.worlds.new('Studio')
    sc.world.use_nodes=True; sc.world.node_tree.nodes.get('Background').inputs[0].default_value=(.2,.23,.3,1)
    sc.world.node_tree.nodes.get('Background').inputs[1].default_value=.35
    sc.render.engine='CYCLES'; sc.cycles.samples=24; sc.cycles.use_denoising=True
    sc.render.resolution_x=768; sc.render.resolution_y=768; sc.render.resolution_percentage=100
    sc.render.image_settings.file_format='PNG'; sc.render.filepath=str(path); bpy.ops.render.render(write_still=True)


def finish(out,rig,meshes,actions,expected,sockets,extent,stumps=(),events=None):
    report=export_glb(out,rig,meshes,actions,stumps)
    report['bones']=[b.name for b in rig.data.bones]; report['sockets']=sockets
    report['duration_frames']=expected; report['event_frames']=events or {}; report['fps']=30
    report['missing_animations']=sorted(set(expected)-set(report['animations']))
    report['missing_bones']=sorted(set(report['bones'])-set(report['nodes']))
    report['missing_objects']=sorted({o.name for o in meshes}-set(report['nodes']))
    report['budget_triangles_ok']=report['triangles']<=15000; report['budget_bytes_ok']=report['bytes']<=1024**2
    report['stump_visibility_note']='glTF does not guarantee Blender hide_render on import; initial visibility must be checked in Godot.' if stumps else None
    Path(out).with_name('report.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps(report,indent=2)); render_preview(Path(out).with_name('preview.png'),rig,actions[0],extent)
    if report['missing_animations'] or report['missing_bones'] or report['missing_objects'] or 'Blink' not in report['morphs'] or not report['has_Tint']:
        raise RuntimeError('GLB validation failed; see report.json')
