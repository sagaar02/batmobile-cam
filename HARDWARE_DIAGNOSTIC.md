# Hardware Diagnostic Guide - Left Motor Not Working

## Problem
Only the RIGHT side motors (front-right + rear-right) are moving.
The LEFT side motors (front-left + rear-left) are completely silent.

## Root Cause
This is a **hardware wiring issue** with the left motor driver (L298 #1), NOT a software issue.

---

## Pin Configuration (from code)
```
Left Side (L298 #1):
- IN1 = D2 (Arduino pin 2)
- IN2 = D3 (Arduino pin 3)
- ENA = D5 (Arduino pin 5) - PWM speed control

Right Side (L298 #2):
- IN1 = D4 (Arduino pin 4)
- IN2 = D7 (Arduino pin 7)
- ENA = D6 (Arduino pin 6) - PWM speed control
```

---

## Diagnostic Steps

### Step 1: Check Power to L298 #1 (Left Driver)
1. **Verify the L298 #1 has power:**
   - Check the power LED on L298 #1 is ON
   - Measure voltage at the +12V input terminal (should match your battery voltage)
   - Check GND connection is secure

2. **Check the 5V jumper:**
   - Most L298N boards have a jumper for 5V regulator
   - If using external 5V, remove the jumper
   - If using onboard regulator, keep jumper in place

### Step 2: Verify Arduino Pin Connections
**For L298 #1 (Left Side):**
1. IN1 wire goes to Arduino pin **D2**
2. IN2 wire goes to Arduino pin **D3**
3. ENA wire goes to Arduino pin **D5** (this is critical - it's the PWM speed pin)

**Common mistakes:**
- ENA not connected at all (motor won't move even if IN1/IN2 are correct)
- ENA connected to wrong pin
- Loose connection on breadboard/jumper wires

### Step 3: Check L298 #1 Enable Jumper
- The L298N board has a **jumper cap on the ENA pins**
- **REMOVE this jumper** - it must be removed for PWM speed control to work
- Connect your Arduino D5 wire to the ENA pin instead

### Step 4: Test Left Motor Directly
**Bypass the Arduino temporarily:**
1. Disconnect IN1, IN2, ENA from Arduino
2. Connect IN1 to +5V (or 3.3V)
3. Connect IN2 to GND
4. Connect ENA to +5V
5. Left motors should spin

If motors don't spin → L298 #1 is faulty or motor wiring is wrong
If motors DO spin → Arduino connection issue

### Step 5: Swap Drivers (Diagnostic Test)
**Temporarily swap the two L298 boards:**
1. Swap all wires between L298 #1 and L298 #2
2. Upload code and test

**Result A:** Right side still works, left still silent
→ Problem is with the **Arduino pins** (D2, D3, D5) or **wiring**

**Result B:** Left side now works, right side silent
→ Problem is with the **L298 #1 board** (it's faulty)

---

## Most Likely Issues (in order)

### 1. ENA (D5) Not Connected ⭐ MOST COMMON
- The enable pin (ENA) **must** be connected to Arduino D5
- Without this, the motor driver is disabled
- Check: Is there a wire from Arduino D5 to L298 #1 ENA pin?
- Check: Is the ENA jumper removed from L298 #1?

### 2. Loose/Wrong Wiring
- Use a multimeter to verify continuity:
  - Arduino D2 → L298 #1 IN1
  - Arduino D3 → L298 #1 IN2
  - Arduino D5 → L298 #1 ENA

### 3. Faulty L298 #1 Board
- The L298 chip may be damaged
- Try swapping with L298 #2 to confirm

### 4. Motor Wiring Issue
- Both left motors must be wired in parallel to L298 #1 outputs
- Check polarity is consistent for both left motors

### 5. Insufficient Power
- L298N needs adequate current
- 4 motors draw significant current
- Check battery voltage under load (should not drop below 7V)
- Ensure battery can supply at least 2-3A

---

## Quick Test Code
Upload this to verify left motor pins are working:

```cpp
void setup() {
  pinMode(2, OUTPUT);  // IN1
  pinMode(3, OUTPUT);  // IN2
  pinMode(5, OUTPUT);  // ENA
  
  // Force left motor forward at full speed
  digitalWrite(2, HIGH);
  digitalWrite(3, LOW);
  analogWrite(5, 255);
}

void loop() {
  // Left motor should spin continuously
}
```

If left motors spin with this code → main code has a logic error
If left motors DON'T spin → hardware issue confirmed

---

## Wiring Checklist

- [ ] L298 #1 power LED is ON
- [ ] Battery voltage is adequate (>7V)
- [ ] ENA jumper is REMOVED from L298 #1
- [ ] Arduino D2 → L298 #1 IN1 (verified with multimeter)
- [ ] Arduino D3 → L298 #1 IN2 (verified with multimeter)
- [ ] Arduino D5 → L298 #1 ENA (verified with multimeter)
- [ ] Both left motors connected to L298 #1 OUT1/OUT2
- [ ] GND connection between Arduino and L298 #1
- [ ] Tried the quick test code above

---

## Next Steps
1. Go through the checklist above
2. Focus on the ENA connection (pin D5) - this is the most common issue
3. Try the quick test code
4. Report back which step revealed the problem
