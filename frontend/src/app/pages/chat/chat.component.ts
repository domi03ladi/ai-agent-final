import {Component, ElementRef, ViewChild, OnInit} from '@angular/core';
import {Message} from "../../types/message.model";
import {ChatMessageComponent} from "../../components/chat-message/chat-message.component";
import {PromptSuggestionsComponent} from "../../components/prompt-suggestions/prompt-suggestions.component";
import { CommonModule, NgClass } from "@angular/common";
import {FormsModule} from "@angular/forms";
import {AiResponseService} from "../../services/ai-response.service";
import {animate, style, transition, trigger} from "@angular/animations";
import { timer } from "rxjs";

@Component({
  selector: 'app-chat',
  imports: [
    ChatMessageComponent,
    PromptSuggestionsComponent,
    FormsModule,
    NgClass,
    CommonModule
],
  templateUrl: './chat.component.html',
  styleUrl: './chat.component.scss',
  standalone: true,
  animations: [
    trigger('fadeInSlide', [
      transition(':enter', [
        style({opacity: 0, transform: 'translateY(20px)'}),
        animate('400ms ease-out', style({opacity: 1, transform: 'translateY(0px)'}))
      ])
    ])
  ]
})
export class ChatComponent implements OnInit{

  //textarea for chats prompts
  @ViewChild('textInput') textInput!: ElementRef<HTMLTextAreaElement>;

  currentMessage: string = '';
  messages: Message[] = [];
  waiting: boolean = false;
  backendOnline: boolean = true;

  constructor(private aiResponseService : AiResponseService) {}

  ngOnInit() {
    timer(0, 5000).subscribe(() => {
      this.aiResponseService.healthCheck().subscribe({
        next: () => this.backendOnline = true,
        error: () => this.backendOnline = false
      });
    });
  }

  onEnter(event: any){
    //shift + enter for new line
    const e = event as unknown as KeyboardEvent;
    if(!e.shiftKey){
      e.preventDefault();
      this.onSubmit();
    }
  }

  onSubmit() {
    if (!this.currentMessage.trim()) return;

    this.messages.push({text: this.currentMessage, sender: 'user', dataPreview: [], timestamp: new Date()});
    this.waiting = true

    this.currentMessage = '';
    this.textInput.nativeElement.style.height = '5px';
    setTimeout(() => this.scrollToBottom(), 0);

    this.aiResponseService.generateAnswer(this.messages[this.messages.length - 1].text).subscribe({
      next: (response) => {
        this.waiting = false;
        this.messages.push({text: response.answer, sender: 'bot', dataPreview: response.data_preview, timestamp: new Date()});
        setTimeout(() => this.scrollToBottom(), 0);
      },
      error: (err) => {
        console.error('Error retrieving the response: ', err);
        this.waiting = false;
        this.messages.push({
          text: 'Entschuldigung, die Verbindung zum Backend ist abgebrochen. Bitte versuche es noch einmal.',
          sender: 'bot',
          dataPreview: [],
          timestamp: new Date()
        });
        setTimeout(() => this.scrollToBottom(), 0);
      }
    });
  }

  auto_grow() {
    this.textInput.nativeElement.style.height = '5px';
    this.textInput.nativeElement.style.height = this.textInput.nativeElement.scrollHeight + 'px';
  }

  getInputPosition(): string{
    if(this.messages.length > 0){
      return 'bottom';
    }
    return 'middle';
  }

  scrollToBottom() {
    window.scrollTo(0, (window.document.body.scrollHeight - window.innerHeight));
  }

  useSuggestion(prompt: string) {
    this.currentMessage = prompt;
    this.onSubmit();
  }
}
