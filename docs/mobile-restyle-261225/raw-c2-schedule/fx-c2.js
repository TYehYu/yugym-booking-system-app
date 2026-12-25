/* C2 工作規則：員工的固定休與規則各不相同。全部虛構。 */
const f=require('./fx-c1.js');
const set=(id,o)=>Object.assign(f.employees.find(e=>e.id===id)||{},o);
set('E-MGR',{fixed_off_days:'0,1',can_substitute:true});
set('E-DESK',{fixed_off_days:'3',need_duty:true});
set('E-C1',{fixed_off_days:'2,4,6',can_substitute:true});
set('E-C2',{fixed_off_days:'',can_substitute:false});
module.exports=f;
