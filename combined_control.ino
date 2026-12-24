#include <Adafruit_PWMServoDriver.h>
#include <Wire.h>

/*
  BATMOBILE ULTIMATE CONTROL v6
  - Driving: Simplified 4WD/Tank Steer
  - Neck: Smooth targeting (Channels 1 & 2)
  - Hands: FULL control (Channels 3, 4, 5, 6)
  - Lighting: Full RGB support for Front (6,7,8) and Back (9,10,11)
  - Failsafe: Stops motors and centers all servos on Bluetooth disconnect
*/

Adafruit_PWMServoDriver pwm = Adafruit_PWMServoDriver();

#define SERVOMIN 150
#define SERVOMAX 600
#define SERVO_FREQ 50

// PCA9685 Channel Mapping
const int CH_NECK_PITCH = 1;
const int CH_NECK_YAW = 0;
const int CH_R_SHOULDER = 2;
const int CH_R_ELBOW = 3;
const int CH_L_SHOULDER = 4;
const int CH_L_ELBOW = 5;

// RGB LED Pins (D6-D8 Front, D9-D11 Back)
#define FRONT_R 6
#define FRONT_G 7
#define FRONT_B 8
#define BACK_R 9
#define BACK_G 10
#define BACK_B 11

// Light Calibration: Set to true if LEDs are "Common Anode" (ON by default)
const bool COMMON_ANODE = false;

// Motor Speed Settings (0-255)
int motorSpeed = 230; // High speed for torque

// Smoothing & Timing
const int SERVO_STEP_INTERVAL = 20;
const int BT_TIMEOUT = 500; // Safer failsafe window
unsigned long lastRxTime = 0;
unsigned long lastServoStepTime = 0;

// Software Pulsing for ultra-low speed
unsigned long lastPulseTime = 0;
bool pulseState = true;
const int pulseOnDuration = 20;
const int pulseOffDuration = 40;
char activeDriveCmd = 'S';

// Current Positions
int posNeckPitch = 90, posNeckYaw = 90;
int posRShoulder = 90, posRElbow = 90;
int posLShoulder = 90, posLElbow = 90;

// Track if servos actually need updating
bool servosMoved = false;

// Target Positions
int tarNeckPitch = 90, tarNeckYaw = 90;
int tarRShoulder = 90, tarRElbow = 90;
int tarLShoulder = 90, tarLElbow = 90;

void setup() {
  Serial.begin(9600);
  delay(500);
  Serial.println("BAT_SYSTEM_READY");

  // Motor Pins (D2-5 Right side, A0-3 Left/Back side)
  int motorPins[] = {2, 3, 4, 5, A0, A1, A2, A3};
  for (int i = 0; i < 8; i++) {
    pinMode(motorPins[i], OUTPUT);
    digitalWrite(motorPins[i], LOW);
  }

  // RGB Pins
  pinMode(FRONT_R, OUTPUT);
  pinMode(FRONT_G, OUTPUT);
  pinMode(FRONT_B, OUTPUT);
  pinMode(BACK_R, OUTPUT);
  pinMode(BACK_G, OUTPUT);
  pinMode(BACK_B, OUTPUT);
  lightsOff();

  // PWM Driver
  pwm.begin();
  pwm.setPWMFreq(SERVO_FREQ);

  // Initial Centering
  syncServos();
  lastRxTime = millis();
}

void loop() {
  unsigned long now = millis();

  if (Serial.available() > 0) {
    char cmd = Serial.read();
    lastRxTime = now;

    // --- Driving ---
    if (cmd == 'F' || cmd == 'B' || cmd == 'L' || cmd == 'R' || cmd == 'S') {
      activeDriveCmd = cmd;
    }

    // --- Neck ---
    else if (cmd == 'i')
      tarNeckPitch = constrain(tarNeckPitch - 15, 10, 170);
    else if (cmd == 'k')
      tarNeckPitch = constrain(tarNeckPitch + 15, 10, 170);
    else if (cmd == 'j')
      tarNeckYaw = constrain(tarNeckYaw + 15, 0, 180);
    else if (cmd == 'l')
      tarNeckYaw = constrain(tarNeckYaw - 15, 0, 180);
    else if (cmd == 'c') {
      tarNeckPitch = 90;
      tarNeckYaw = 90;
    }

    // --- Hands ---
    else if (cmd == 'U')
      tarLShoulder = constrain(tarLShoulder + 20, 10, 170);
    else if (cmd == 'u')
      tarLShoulder = constrain(tarLShoulder - 20, 10, 170);
    else if (cmd == 'O')
      tarLElbow = constrain(tarLElbow + 20, 10, 170);
    else if (cmd == 'o')
      tarLElbow = constrain(tarLElbow - 20, 10, 170);
    else if (cmd == 'V')
      tarRShoulder = constrain(tarRShoulder + 20, 10, 170);
    else if (cmd == 'v')
      tarRShoulder = constrain(tarRShoulder - 20, 10, 170);
    else if (cmd == 'P')
      tarRElbow = constrain(tarRElbow + 20, 10, 170);
    else if (cmd == 'p')
      tarRElbow = constrain(tarRElbow - 20, 10, 170);
    else if (cmd == 'm') {
      tarLShoulder = 90;
      tarLElbow = 90;
      tarRShoulder = 90;
      tarRElbow = 90;
    }

    // --- Front Lights ---
    else if (cmd == 'w')
      setFrontLight(0, 0, 0);
    else if (cmd == '1')
      setFrontLight(1, 0, 0);
    else if (cmd == '2')
      setFrontLight(0, 1, 0);
    else if (cmd == '3')
      setFrontLight(0, 0, 1);
    else if (cmd == '4')
      setFrontLight(1, 1, 0);
    else if (cmd == '5')
      setFrontLight(0, 1, 1);
    else if (cmd == '6')
      setFrontLight(1, 0, 1);
    else if (cmd == '7')
      setFrontLight(1, 1, 1);

    // --- Back Lights (Matched to new Flutter commands) ---
    else if (cmd == 'x')
      setBackLight(0, 0, 0);
    else if (cmd == '8')
      setBackLight(1, 0, 0);
    else if (cmd == '9')
      setBackLight(0, 1, 0);
    else if (cmd == 'a')
      setBackLight(0, 0, 1);
    else if (cmd == 'd')
      setBackLight(1, 1, 0);
    else if (cmd == 'e')
      setBackLight(0, 1, 1);
    else if (cmd == 'f')
      setBackLight(1, 0, 1);
    else if (cmd == 'g')
      setBackLight(1, 1, 1);
  }

  // --- Software Pulsing & Motor Control ---
  if (now - lastPulseTime > (pulseState ? pulseOnDuration : pulseOffDuration)) {
    pulseState = !pulseState;
    lastPulseTime = now;
  }

  // --- Failsafe ---
  if (now - lastRxTime > BT_TIMEOUT) {
    activeDriveCmd = 'S';
    tarNeckPitch = 90;
    tarNeckYaw = 90;
    tarLShoulder = 90;
    tarLElbow = 90;
    tarRShoulder = 90;
    tarRElbow = 90;
  }

  // --- Smooth Servo Engine ---
  if (now - lastServoStepTime > SERVO_STEP_INTERVAL) {
    lastServoStepTime = now;
    servosMoved = false;

    int oldPitch = posNeckPitch;
    int oldYaw = posNeckYaw;
    int oldLShoulder = posLShoulder;
    int oldLElbow = posLElbow;
    int oldRShoulder = posRShoulder;
    int oldRElbow = posRElbow;

    posNeckPitch = stepPos(posNeckPitch, tarNeckPitch);
    posNeckYaw = stepPos(posNeckYaw, tarNeckYaw);
    posLShoulder = stepPos(posLShoulder, tarLShoulder);
    posLElbow = stepPos(posLElbow, tarLElbow);
    posRShoulder = stepPos(posRShoulder, tarRShoulder);
    posRElbow = stepPos(posRElbow, tarRElbow);

    if (posNeckPitch != oldPitch || posNeckYaw != oldYaw ||
        posLShoulder != oldLShoulder || posLElbow != oldLElbow ||
        posRShoulder != oldRShoulder || posRElbow != oldRElbow) {
      servosMoved = true;
    }

    if (servosMoved) {
      syncServos();
    }
  }

  // Apply motor output based on command and pulse state
  if (activeDriveCmd == 'S') {
    stopRobot();
  } else if (activeDriveCmd == 'L' || activeDriveCmd == 'R') {
    // Turning ALWAYS uses 100% duty cycle for torque
    if (activeDriveCmd == 'L') turnLeft();
    else if (activeDriveCmd == 'R') turnRight();
  } else if (!pulseState) {
    // F/B moves use pulsing
    stopRobot();
  } else {
    if (activeDriveCmd == 'F') moveForward();
    else if (activeDriveCmd == 'B') moveBackward();
  }
}

int stepPos(int curr, int target) {
  if (curr < target)
    return curr + 1;
  if (curr > target)
    return curr - 1;
  return curr;
}

void syncServos() {
  setServoPulse(CH_NECK_PITCH, posNeckPitch);
  setServoPulse(CH_NECK_YAW, posNeckYaw);
  setServoPulse(CH_R_SHOULDER, posRShoulder);
  setServoPulse(CH_R_ELBOW, posRElbow);
  setServoPulse(CH_L_SHOULDER, posLShoulder);
  setServoPulse(CH_L_ELBOW, posLElbow);
}

void setServoPulse(int ch, int deg) {
  int pulse = map(deg, 0, 180, SERVOMIN, SERVOMAX);
  pwm.setPWM(ch, 0, pulse);
}

void moveForward() {
  analogWrite(2, motorSpeed);
  analogWrite(5, motorSpeed);
  analogWrite(A0, motorSpeed);
  analogWrite(A2, motorSpeed);
  digitalWrite(3, LOW);
  digitalWrite(4, LOW);
  digitalWrite(A1, LOW);
  digitalWrite(A3, LOW);
}

void moveBackward() {
  analogWrite(3, motorSpeed);
  analogWrite(4, motorSpeed);
  analogWrite(A1, motorSpeed);
  analogWrite(A3, motorSpeed);
  digitalWrite(2, LOW);
  digitalWrite(5, LOW);
  digitalWrite(A0, LOW);
  digitalWrite(A2, LOW);
}

void turnLeft() {
  analogWrite(2, motorSpeed);
  analogWrite(5, motorSpeed);
  analogWrite(A1, motorSpeed);
  analogWrite(A3, motorSpeed);

  digitalWrite(3, LOW);
  digitalWrite(4, LOW);
  digitalWrite(A0, LOW);
  digitalWrite(A2, LOW);
}

void turnRight() {
  analogWrite(A0, motorSpeed);
  analogWrite(A2, motorSpeed);
  analogWrite(3, motorSpeed);
  analogWrite(4, motorSpeed);

  digitalWrite(A1, LOW);
  digitalWrite(A3, LOW);
  digitalWrite(2, LOW);
  digitalWrite(5, LOW);
}

void stopRobot() {
  int pins[] = {2, 3, 4, 5, A0, A1, A2, A3};
  for (int i = 0; i < 8; i++)
    digitalWrite(pins[i], LOW);
}

void setFrontLight(bool r, bool g, bool b) {
  if (COMMON_ANODE) {
    digitalWrite(FRONT_R, !r);
    digitalWrite(FRONT_G, !g);
    digitalWrite(FRONT_B, !b);
  } else {
    digitalWrite(FRONT_R, r);
    digitalWrite(FRONT_G, g);
    digitalWrite(FRONT_B, b);
  }
}

void setBackLight(bool r, bool g, bool b) {
  if (COMMON_ANODE) {
    digitalWrite(BACK_R, !r);
    digitalWrite(BACK_G, !g);
    digitalWrite(BACK_B, !b);
  } else {
    digitalWrite(BACK_R, r);
    digitalWrite(BACK_G, g);
    digitalWrite(BACK_B, b);
  }
}

void lightsOff() {
  setFrontLight(0, 0, 0);
  setBackLight(0, 0, 0);
}
