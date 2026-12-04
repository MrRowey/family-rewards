import { describe, expect, it, vi } from "vitest";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { KidDashboard, type Child } from "./KidDashboard";

vi.mock("@/components/AvatarDisplay", () => ({ default: () => null }));
const child: Child = { id: "child-a", name: "Alex", avatar: "🙂", stars: 10, avatarCoins: 0, progress: { level: 1, current: 0, required: 100, percent: 0 }, ageYears: 6, kioskMode: "AUTO" };
function render(profile: Child) {
 return renderToStaticMarkup(createElement(KidDashboard, { child: profile, tasks: [{id:"task",title:"Make bed",icon:"🛏️",starValue:3}], waitingTasks: [], doneTasks: [], checkedSubsteps: {}, submitting:false, syncError:false, completionMessage:"", kioskConfig:{largeKioskText:false,reducedMotion:true}, navigate:vi.fn(),toggleSubstep:vi.fn(),handleCompleteChore:vi.fn() }));
}
describe("rendered kiosk layouts", () => {
 it.each([[6,"junior","My Chores","I did it!"],[10,"explorer","Challenge progress","Mark Completed!"],[14,"teen","Task summary","Submit task"]] as const)("renders age %s as %s", (ageYears,mode,heading,action) => {
 const html=render({...child,ageYears});
 expect(html).toContain('data-kiosk-mode="'+mode+'"');
 expect(html).toContain(heading);
 expect(html).toContain(action);
 expect(html).toContain("Make bed");
 });
 it("renders parent override and restores automatic mode", () => {
 expect(render({...child,kioskMode:"TEEN"})).toContain('data-kiosk-mode="teen"');
 expect(render({...child,kioskMode:"AUTO"})).toContain('data-kiosk-mode="junior"');
 });
 it("renders the selected child's identity and layout independently", () => {
 const html=render({...child,id:"child-b",name:"Sam",ageYears:14});
 expect(html).toContain("Sam");
 expect(html).not.toContain("Alex");
 expect(html).toContain('data-kiosk-mode="teen"');
 });
});
