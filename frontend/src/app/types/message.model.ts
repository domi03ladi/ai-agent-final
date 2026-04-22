export interface Message{
  text: string;
  dataPreview: { [key: string]: string | number | boolean | null }[];
  sender: 'user' | 'bot';
  timestamp: Date;
}
