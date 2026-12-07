import { z } from "zod";

export const onboardingSchema = z.object({
  acknowledged: z.literal(true),
  pin: z.string().regex(/^\d{4,8}$/),
  children: z.array(z.object({
    name: z.string().trim().min(1).max(50),
    dob: z.iso.date().refine(value => value <= new Date().toISOString().slice(0, 10), "Birth date cannot be in the future"),
  }).strict()).min(1).max(20),
  chores: z.array(z.object({
    title: z.string().trim().min(1).max(100),
    icon: z.string().min(1).max(64),
    starValue: z.number().int().min(1).max(100000),
    minAge: z.number().int().min(0).max(100),
    maxAge: z.number().int().min(0).max(100),
    subSteps: z.array(z.string().trim().min(1).max(200)).max(50),
  }).strict().refine(task => task.minAge <= task.maxAge)).min(1).max(50),
  rewards: z.array(z.object({
    title: z.string().trim().min(1).max(100),
    starCost: z.number().int().min(1).max(1000000),
    monthlyStock: z.number().int().min(1).max(1000000),
  }).strict()).min(4).max(5),
}).strict();
