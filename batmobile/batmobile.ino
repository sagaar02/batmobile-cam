#include <Adafruit_PWMServoDriver.h>
#include <Wire.h>

/*
  BATMOBILE ULTIMATE CONTROL v6
  - Driving: Simplified 4WD/Tank Steer
  - Neck: Smooth targeting (Channels 1 & 2)
  - Hands: NEW Smooth targeting (Channels 3, 4, 5, 6)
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
const int CH_L_HAND_LIFT = 3;
const int CH_L_HAND_GRIP = 4;
const int CH_R_HAND_LIFT = 5;
const int CH_R_HAND_GRIP = 6;

// RGB LED Pins (D6-D8 Front, D9-D11 Back)
#define FRONT_R 6
#define FRONT_G 7
#define FRONT_B 8
#define BACK_R 9
#define BACK_G 10
#define BACK_B 11

// Motor Speed Settings (0-255)
int motorSpeed = 150; // Adjust this value to set the desired speed

// Smoothing & Timing
const int SERVO_STEP_INTERVAL = 20;
const int BT_TIMEOUT = 1000;
unsigned long lastRxTime = 0;
unsigned long lastServoStepTime = 0;

// Current Positions
int posNeckPitch = 90, posNeckYaw = 90;
int posLHandLift = 90, posLHandGrip = 90;
int posRHandLift = 90, posRHandGrip = 90;

// Target Positions
int tarNeckPitch = 90, tarNeckYaw = 90;
int tarLHandLift = 90, tarLHandGrip = 90;
int tarRHandLift = 90, tarRHandGrip = 90;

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
    if (cmd == 'F')
      moveForward();
    else if (cmd == 'B')
      moveBackward();
    else if (cmd == 'L')
      turnLeft();
    else if (cmd == 'R')
      turnRight();
    else if (cmd == 'S')
      stopRobot();

    // --- Neck ---
    else if (cmd == 'i')
      tarNeckPitch = constrain(tarNeckPitch + 15, 10, 170);
    else if (cmd == 'k')
      tarNeckPitch = constrain(tarNeckPitch - 15, 10, 170);
    else if (cmd == 'j')
      tarNeckYaw = constrain(tarNeckYaw + 15, 0, 180);
    else if (cmd == 'l')
      tarNeckYaw = constrain(tarNeckYaw - 15, 0, 180);
    else if (cmd == 'c') {
      tarNeckPitch = 90;
      tarNeckYaw = 90;
    }

    // --- Hands (New) ---
    else if (cmd == 'U')
      tarLHandLift = constrain(tarLHandLift + 20, 10, 170);
    else if (cmd == 'O')
      tarLHandGrip = constrain(tarLHandGrip + 20, 10, 170);
    else if (cmd == 'V')
      tarRHandLift = constrain(tarRHandLift + 20, 10, 170);
    else if (cmd == 'P')
      tarRHandGrip = constrain(tarRHandGrip + 20, 10, 170);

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

  // --- Failsafe ---
  if (now - lastRxTime > BT_TIMEOUT) {
    stopRobot();
    tarNeckPitch = 90;
    tarNeckYaw = 90;
    tarLHandLift = 90;
    tarLHandGrip = 90;
    tarRHandLift = 90;
    tarRHandGrip = 90;
  }

  // --- Smooth Servo Engine ---
  if (now - lastServoStepTime > SERVO_STEP_INTERVAL) {
    lastServoStepTime = now;
    posNeckPitch = stepPos(posNeckPitch, tarNeckPitch);
    posNeckYaw = stepPos(posNeckYaw, tarNeckYaw);
    posLHandLift = stepPos(posLHandLift, tarLHandLift);
    posLHandGrip = stepPos(posLHandGrip, tarLHandGrip);
    posRHandLift = stepPos(posRHandLift, tarRHandLift);
    posRHandGrip = stepPos(posRHandGrip, tarRHandGrip);
    syncServos();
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
  setServoPulse(CH_L_HAND_LIFT, posLHandLift);
  setServoPulse(CH_L_HAND_GRIP, posLHandGrip);
  setServoPulse(CH_R_HAND_LIFT, posRHandLift);
  setServoPulse(CH_R_HAND_GRIP, posRHandGrip);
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
  analogWrite(A0, motorSpeed);
  analogWrite(A2, motorSpeed);
  analogWrite(3, motorSpeed);
  analogWrite(4, motorSpeed);

  digitalWrite(A1, LOW);
  digitalWrite(A3, LOW);
  digitalWrite(2, LOW);
  digitalWrite(5, LOW);
}

void turnRight() {
  analogWrite(2, motorSpeed);
  analogWrite(5, motorSpeed);
  analogWrite(A1, motorSpeed);
  analogWrite(A3, motorSpeed);

  digitalWrite(3, LOW);
  digitalWrite(4, LOW);
  digitalWrite(A0, LOW);
  digitalWrite(A2, LOW);
}

void stopRobot() {
  int pins[] = {2, 3, 4, 5, A0, A1, A2, A3};
  for (int i = 0; i < 8; i++)
    digitalWrite(pins[i], LOW);
}

void setFrontLight(bool r, bool g, bool b) {
  digitalWrite(FRONT_R, r);
  digitalWrite(FRONT_G, g);
  digitalWrite(FRONT_B, b);
}

void setBackLight(bool r, bool g, bool b) {
  digitalWrite(BACK_R, r);
  digitalWrite(BACK_G, g);
  digitalWrite(BACK_B, b);
}

void lightsOff() {
  setFrontLight(0, 0, 0);
  setBackLight(0, 0, 0);
}
