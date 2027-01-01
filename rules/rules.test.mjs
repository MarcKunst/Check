// Draait tegen de Firestore-emulator: zie .github/workflows/app.yml.
import { readFileSync } from "node:fs";
import { after, before, beforeEach, test } from "node:test";
import { assertFails, assertSucceeds, initializeTestEnvironment } from "@firebase/rules-unit-testing";
import { arrayUnion, collection, deleteDoc, doc, getDoc, getDocs, setDoc, updateDoc } from "firebase/firestore";

const HOME = "ABCDEFGH2345";
const item = { shop: "lidl", name: "Melk", emoji: "🥛", qty: "", done: false, at: 1, uses: 1 };
let env;
const as = (id) => env.authenticatedContext(id).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-check",
    firestore: { rules: readFileSync(new URL("./firestore.rules", import.meta.url), "utf8") },
  });
});
beforeEach(async () => {
  await env.clearFirestore();
  await setDoc(doc(as("marc"), "homes", HOME), { members: ["marc"] });
  await setDoc(doc(as("marc"), "homes", HOME, "items", "lidl-melk"), item);
});
after(() => env.cleanup());

test("wie de code kent, kan meedoen en dan lezen en schrijven", async () => {
  const sharon = as("sharon");
  await assertFails(getDocs(collection(sharon, "homes", HOME, "items")));
  await assertSucceeds(updateDoc(doc(sharon, "homes", HOME), { members: arrayUnion("sharon") }));
  await assertSucceeds(getDocs(collection(sharon, "homes", HOME, "items")));
  await assertSucceeds(setDoc(doc(sharon, "homes", HOME, "items", "lidl-brood"), item));
  await assertSucceeds(deleteDoc(doc(sharon, "homes", HOME, "items", "lidl-melk")));
  // Nog een keer meedoen mag ook, na een herstart van de app.
  await assertSucceeds(updateDoc(doc(sharon, "homes", HOME), { members: arrayUnion("sharon") }));
});

test("een vreemde komt nergens bij", async () => {
  for (const db of [as("vreemde"), env.unauthenticatedContext().firestore()]) {
    await assertFails(getDoc(doc(db, "homes", HOME)));
    await assertFails(getDocs(collection(db, "homes")));
    await assertFails(getDocs(collection(db, "homes", HOME, "items")));
    await assertFails(setDoc(doc(db, "homes", HOME, "items", "x"), item));
    await assertFails(deleteDoc(doc(db, "homes", HOME, "items", "lidl-melk")));
    await assertFails(setDoc(doc(db, "anders", "x"), { a: 1 }));
  }
});

test("je kunt niemand anders toevoegen of eruit gooien", async () => {
  const x = as("x");
  await assertFails(updateDoc(doc(x, "homes", HOME), { members: arrayUnion("x", "y") }));
  await assertFails(updateDoc(doc(x, "homes", HOME), { members: ["x"] }));
  await assertFails(updateDoc(doc(as("marc"), "homes", HOME), { members: ["marc", "y"] }));
  await assertFails(deleteDoc(doc(as("marc"), "homes", HOME)));
});

test("een code die niet bestaat of te kort is", async () => {
  await assertFails(updateDoc(doc(as("x"), "homes", "ZZZZZZZZZZZZ"), { members: arrayUnion("x") }));
  await assertFails(setDoc(doc(as("x"), "homes", "KORT"), { members: ["x"] }));
});

test("rare gegevens worden geweigerd", async () => {
  const ref = doc(as("marc"), "homes", HOME, "items", "y");
  await assertFails(setDoc(ref, { ...item, extra: 1 }));
  await assertFails(setDoc(ref, { ...item, name: "a".repeat(300) }));
  await assertFails(setDoc(ref, { name: "Melk" }));
});
