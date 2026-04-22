import {Component, Input} from '@angular/core';
import {DecimalPipe, formatDate, NgClass} from "@angular/common";
import {Message} from "../../types/message.model";
import { registerLocaleData } from '@angular/common';
import localeDe from "@angular/common/locales/de";
import {ClipboardModule} from "@angular/cdk/clipboard";
import {animate, style, transition, trigger} from "@angular/animations";
import {MarkdownComponent} from "ngx-markdown";
registerLocaleData(localeDe, "de");

@Component({
  selector: 'app-chat-message',
  imports: [
    NgClass,
    ClipboardModule,
    MarkdownComponent
  ],
  templateUrl: './chat-message.component.html',
  styleUrl: './chat-message.component.scss',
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
export class ChatMessageComponent {
  @Input() message!: Message;
  copied: boolean = false;


  get tableColumns(): string[] {
    if(this.message.dataPreview && this.message.dataPreview.length > 0){
      return Object.keys(this.message.dataPreview[0]);
    }
    return [];
  }

  getFormatedDate(): string{
    const format = 'HH:mm';
    const timestamp = this.message.timestamp;
    const locale = 'de';
    return formatDate(timestamp, format, locale);
  }

  toggleCopie(): void{
    this.copied = true;
    setTimeout(() => this.copied = false, 2000);
  }

}
