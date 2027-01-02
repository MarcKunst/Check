// De andere telefoon in de emulatortest.
//   node partner.mjs CODE add Kaas    zet kaas op de lijst van Lidl
//   node partner.mjs CODE list        toont alle producten als JSON
import { initializeApp } from "firebase/app";
import { connectAuthEmulator, createUserWithEmailAndPassword, getAuth, signInWithEmailAndPassword } from "firebase/auth";
import { arrayUnion, collection, connectFirestoreEmulator, doc, getDocs, getFirestore, setDoc, updateDoc } from "firebase/firestore";

const [code, action, name] = process.argv.slice(2);
const app = initializeApp({ apiKey: "demo", projectId: "demo-check" });
const auth = getAuth(app);
connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
const db = getFirestore(app);
connectFirestoreEmulator(db, "127.0.0.1", 8080);
// Steeds dezelfde gebruiker, want een huishouden heeft hooguit 20 leden. Bestaat alleen in de emulator.
const login = [auth, "sharon@example.com", "emulator"];
const { user } = await signInWithEmailAndPassword(...login)
  .catch(() => createUserWithEmailAndPassword(...login));
await updateDoc(doc(db, "homes", code), { members: arrayUnion(user.uid) });
const items = collection(db, "homes", code, "items");
if (action === "add") {
  await setDoc(doc(items, `lidl-${name.toLowerCase()}`), {
    shop: "lidl", name, emoji: "🧀", qty: "", done: false, at: Date.now(), uses: 1,
  });
} else {
  console.log(JSON.stringify((await getDocs(items)).docs.map((d) => d.data())));
}
process.exit(0);
