// First-time creation identifies the child in the body; PATCH identifies it in the URL.
export function avatarSavePayload<T>(firstAvatar: boolean, childId: string, theme: string, config: T) {
  return firstAvatar ? { childId, theme, config } : { theme, config };
}
